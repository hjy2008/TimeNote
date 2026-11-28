package com.example.tasks_flutter

import android.app.ActivityManager
import android.app.usage.UsageStatsManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.service.notification.NotificationListenerService
import android.util.Log
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 通知监听「自动重连状态机」（2.14.2）。
 *
 * 背景：2.7.0 ~ 2.14.1 的重连只有一招 —— [NotificationListenerService.requestRebind]。
 * 系统一旦在底层拒绝重绑（监听绑定状态卡死 / 监听被系统或 ROM 软掉线 / 组件被优化器
 * 禁用），4 处调用点都会无限地请求同一个无效 API，用户看到的就是
 * 「重新连接按了很多次也连不上」。
 *
 * 现在把重连收敛成一个状态机，按失败时长逐级升级：
 * 1. 0 ~ 45s：[requestRebind]，间隔 2s → 4s → 8s；
 * 2. 45 ~ 90s：先 [NotificationListenerService.requestUnbind] 再 requestRebind
 *    （解掉可能卡死的旧绑定）；
 * 3. 90s 之后：**开关监听组件**（`setComponentEnabledSetting` 禁用 → 600ms 后恢复，
 *    `DONT_KILL_APP` 不杀进程），强制系统重新走一遍绑定流程；
 *    每次升级至少间隔 8 分钟，失败继续按 30s 重试；
 * 4. 持续失败 ≥ 5 分钟：状态标为 [STATE_NEEDS_USER]，界面提示用户手动
 *    把「通知使用权」关掉再打开（这是 App 唯一无法代替用户完成的一步）。
 *
 * 如果检查到监听组件本身被系统 / 优化器禁用，会**先直接启用**再重绑（不消耗升级次数）。
 *
 * 触发点（最终都会进到本状态机）：
 * - [ScheduleNotificationListener.onListenerDisconnected]（系统解绑，主进程活着时最快）；
 * - [MainActivity.onResume] / 手动点「重新连接」；
 * - [ListenerWatchdog] 的 15s 巡检；
 * - [ListenerRepairReceiver]：`:keepalive` 进程发现监听心跳过期时显式广播唤醒主进程；
 * - [PackageReplacedReceiver] / [BootReceiver]。
 *
 * 状态与失败计数持久化在 SharedPreferences（只有主进程读写），进程被杀后重新拉起
 * 也能接着之前的升级进度，不会「重启一次从 0 开始、永远走不到组件开关」。
 */
object ListenerRepair {

    private const val TAG = "MessageGuard"

    // ── 持久化（只有主进程读写，跨进程靠心跳文件 / 广播）──
    private const val PREF = "tasks_listener_repair"
    private const val KEY_ATTEMPTS = "attempts"
    private const val KEY_FAIL_SINCE = "fail_since"
    private const val KEY_LAST_TRY = "last_try"
    private const val KEY_LAST_TOGGLE = "last_toggle"
    private const val KEY_TOGGLES = "toggles"
    private const val KEY_LAST_RESULT = "last_result"

    // ── 对外状态（MessageGuard.getState 直接返回给 Flutter）──
    const val STATE_CONNECTED = "connected"
    const val STATE_REBINDING = "rebinding"
    const val STATE_NEEDS_USER = "needsUser"
    const val STATE_IDLE = "idle"

    /// 连接正常时的巡检间隔
    private const val CHECK_MS = 15_000L

    /// 断开后的重试节奏
    private const val FIRST_RETRY_MS = 2_000L
    private const val MAX_FAST_RETRY_MS = 8_000L

    /// 失败多久后升级：解绑重绑 / 组件开关 / 提示用户手动处理
    private const val UNBIND_AT_MS = 45_000L
    private const val TOGGLE_AT_MS = 90_000L
    private const val NEEDS_USER_AT_MS = 5 * 60_000L

    /// 组件开关的最小间隔（避免把系统惹毛）与「禁用」保持时长
    private const val TOGGLE_COOLDOWN_MS = 8 * 60_000L
    private const val TOGGLE_HOLD_MS = 600L

    /// 诊断日志（可复制给开发者）
    private const val LOG_FILE = "listener_repair.log"
    private const val LOG_MAX_LINES = 40

    private val main = Handler(Looper.getMainLooper())

    private var appContext: Context? = null
    private var running = false
    private var repairing = false
    private var lastResult = ""

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREF, Context.MODE_PRIVATE)

    private fun now(): Long = System.currentTimeMillis()

    private fun timeText(at: Long = now()): String =
        SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(Date(at))

    private fun ageText(ms: Long): String =
        if (ms == Long.MAX_VALUE || ms < 0) "无" else "${ms / 1000}s 前"

    // ── 诊断日志：logcat + filesDir 小文件（界面上可复制）──

    private fun log(context: Context, message: String) {
        Log.i(TAG, message)
        try {
            val f = File(context.applicationContext.filesDir, LOG_FILE)
            val old = if (f.exists()) f.readLines() else emptyList()
            f.writeText((old + "${timeText()} $message").takeLast(LOG_MAX_LINES).joinToString("\n"))
        } catch (_: Throwable) {
            // 诊断日志写失败不影响修复
        }
    }

    private fun readLog(context: Context): String = try {
        val f = File(context.applicationContext.filesDir, LOG_FILE)
        if (f.exists()) f.readText().trim() else "（暂无）"
    } catch (_: Throwable) {
        "（读取失败）"
    }

    // ── 对外入口 ──

    /** 幂等启动 15s 巡检（进程活着期间有效；进程被回收后由 :keepalive 广播唤醒） */
    fun start(context: Context) {
        val app = context.applicationContext
        appContext = app
        if (running) return
        running = true
        Log.i(TAG, "通知监听守护已启动（自动重连状态机）")
        schedule(FIRST_RETRY_MS)
    }

    /**
     * 按需触发一次修复（不强制）。频繁调用有 10s 冷却。
     *
     * @return 是否真的发起了修复（未授权 / 已连接 / 冷却中返回 false）
     */
    fun request(context: Context, force: Boolean, reason: String = "resume"): Boolean {
        val app = context.applicationContext
        appContext = app
        if (!ListenerRebinder.hasNotificationAccess(app)) return false
        if (ListenerRebinder.isConnected()) {
            onConnected()
            return false
        }
        val p = prefs(app)
        val at = now()
        if (!force && running && at - p.getLong(KEY_LAST_TRY, 0L) < 10_000L) return false
        if (p.getLong(KEY_FAIL_SINCE, 0L) <= 0L) {
            p.edit().putLong(KEY_FAIL_SINCE, at).commit()
        }
        log(app, "触发自动重连（$reason）")
        start(app)
        schedule(300L)
        return true
    }

    /** 用户点「重新连接」：立刻 requestRebind，并在 1.5s 后进入升级流程 */
    fun repairNow(context: Context): Boolean {
        val app = context.applicationContext
        appContext = app
        if (!ListenerRebinder.hasNotificationAccess(app) ||
            ListenerRebinder.isConnected()
        ) {
            return false
        }
        if (prefs(app).getLong(KEY_FAIL_SINCE, 0L) <= 0L) {
            prefs(app).edit().putLong(KEY_FAIL_SINCE, now()).commit()
        }
        log(app, "用户点按「重新连接」：立即请求系统重绑")
        requestRebind(app)
        start(app)
        schedule(1_500L)
        return true
    }

    /** 监听服务连上了（系统回调 / 巡检发现） */
    fun onConnected() {
        val app = appContext ?: return
        val hadFailure = prefs(app).getLong(KEY_FAIL_SINCE, 0L) > 0L
        repairing = false
        clearFailure(app)
        if (hadFailure) {
            lastResult = STATE_CONNECTED
            prefs(app).edit().putString(KEY_LAST_RESULT, "已恢复连接").apply()
            log(app, "通知监听已连接（自动重连结束）")
        }
        if (running) schedule(CHECK_MS)
    }

    /** 监听服务被系统解绑：立刻进入快速重试 */
    fun onDisconnected(context: Context, reason: String) {
        val app = context.applicationContext
        appContext = app
        if (!repairing) {
            log(app, "通知监听断开（$reason），开始自动重连")
        }
        repairing = true
        if (prefs(app).getLong(KEY_FAIL_SINCE, 0L) <= 0L) {
            prefs(app).edit().putLong(KEY_FAIL_SINCE, now()).commit()
        }
        start(app)
        schedule(1_000L)
    }

    fun isRepairing(): Boolean = running && repairing

    fun attempts(context: Context): Int = prefs(context).getInt(KEY_ATTEMPTS, 0)

    // ── 状态 / 诊断（供 Flutter 页面）──

    fun state(context: Context): String {
        val app = context.applicationContext
        if (ListenerRebinder.isConnected()) return STATE_CONNECTED
        if (!ListenerRebinder.hasNotificationAccess(app)) return STATE_IDLE
        val p = prefs(app)
        val at = now()
        // 正在后台重试 / 刚试过：显示「重连中」
        if (isRepairing() && at - p.getLong(KEY_LAST_TRY, 0L) < 60_000L) {
            return STATE_REBINDING
        }
        val failSince = p.getLong(KEY_FAIL_SINCE, 0L)
        val needsUser = p.getString(KEY_LAST_RESULT, "") == "needsUser" ||
            lastResult == STATE_NEEDS_USER
        if (failSince > 0L && at - failSince >= NEEDS_USER_AT_MS && needsUser) {
            return STATE_NEEDS_USER
        }
        return STATE_REBINDING
    }

    fun diagnostics(context: Context): String {
        val app = context.applicationContext
        val p = prefs(app)
        val sb = StringBuilder()
        sb.append("时笺 · 通知监听诊断\n")
        sb.append("时间：${timeText()}  Android ${Build.VERSION.SDK_INT}\n")
        sb.append("设备：${Build.MANUFACTURER} ${Build.MODEL}\n")
        sb.append("版本：${versionName(app)}\n")
        sb.append("监听状态：${state(app)}（已连接=${ListenerRebinder.isConnected()}，")
        sb.append("授权=${ListenerRebinder.hasNotificationAccess(app)}）\n")
        sb.append("监听组件：${componentStateName(app)}\n")
        sb.append("失败开始：${timeText(p.getLong(KEY_FAIL_SINCE, 0L))} · 尝试 ${p.getInt(KEY_ATTEMPTS, 0)} 次")
        sb.append(" · 组件开关 ${p.getInt(KEY_TOGGLES, 0)} 次\n")
        sb.append("上次尝试：${ageText(atAge(p.getLong(KEY_LAST_TRY, 0L)))}")
        sb.append(" · 结果：${p.getString(KEY_LAST_RESULT, "-")}\n")
        sb.append("监听心跳：${ageText(KeepAlive.listenerHeartbeatAgeMs(app))}\n")
        sb.append("常驻服务：开关=${KeepAlive.isEnabled(app)} 运行=${KeepAlive.isRunning(app)}\n")
        sb.append("电池白名单=${ignoringBatteryOptimizations(app)}")
        sb.append(" 后台限制=${backgroundRestricted(app)}")
        sb.append(" 待机分组=${standbyBucket(app)}\n")
        sb.append("最近事件：\n")
        sb.append(readLog(app))
        return sb.toString()
    }

    // ── 状态机主循环 ──

    private fun schedule(delayMs: Long) {
        main.removeCallbacks(tick)
        main.postDelayed(tick, delayMs)
    }

    private val tick = object : Runnable {
        override fun run() {
            val app = appContext ?: return

            // 1) 授权没了：重连没有意义，等用户去开启
            if (!ListenerRebinder.hasNotificationAccess(app)) {
                if (repairing) log(app, "通知使用权未开启，暂停自动重连")
                repairing = false
                schedule(30_000L)
                return
            }

            // 2) 已连接：恢复常规巡检
            if (ListenerRebinder.isConnected()) {
                if (repairing) {
                    repairing = false
                    clearFailure(app)
                    lastResult = STATE_CONNECTED
                    prefs(app).edit().putString(KEY_LAST_RESULT, "已恢复连接").apply()
                    log(app, "通知监听已连接（自动重连结束）")
                } else {
                    clearFailure(app)
                }
                schedule(CHECK_MS)
                return
            }

            // 3) 授权在、监听没连上
            repairing = true

            // 3a) 组件被系统 / 优化器禁用：先直接启用（不消耗升级次数）
            if (ensureComponentEnabled(app)) {
                requestRebind(app)
                schedule(3_000L)
                return
            }

            val p = prefs(app)
            val at = now()
            var failSince = p.getLong(KEY_FAIL_SINCE, 0L)
            if (failSince <= 0L || failSince > at) {
                failSince = at
                p.edit().putLong(KEY_FAIL_SINCE, at).commit()
            }
            val elapsed = at - failSince
            val attempts = p.getInt(KEY_ATTEMPTS, 0) + 1
            p.edit().putInt(KEY_ATTEMPTS, attempts).putLong(KEY_LAST_TRY, at).commit()

            when {
                elapsed >= TOGGLE_AT_MS -> {
                    if (at - p.getLong(KEY_LAST_TOGGLE, 0L) >= TOGGLE_COOLDOWN_MS) {
                        log(
                            app,
                            "自动重连失败 ${elapsed / 1000}s（第 $attempts 次），升级：开关监听组件强制系统重绑"
                        )
                        toggleComponent(app)
                        schedule(5_000L)
                    } else {
                        if (elapsed >= NEEDS_USER_AT_MS) {
                            lastResult = STATE_NEEDS_USER
                            p.edit()
                                .putString(KEY_LAST_RESULT, "needsUser")
                                .apply()
                            if (repairing) {
                                log(
                                    app,
                                    "自动重连持续失败 ${elapsed / 1000}s，需要用户手动关开一次通知使用权"
                                )
                            }
                        }
                        requestRebind(app)
                        schedule(30_000L)
                    }
                }
                elapsed >= UNBIND_AT_MS -> {
                    log(
                        app,
                        "自动重连失败 ${elapsed / 1000}s（第 $attempts 次），升级：解绑后重新请求系统重绑"
                    )
                    unbindAndRebind(app)
                    schedule(10_000L)
                }
                else -> {
                    requestRebind(app)
                    val step = attempts.coerceIn(1, 3) - 1
                    schedule((FIRST_RETRY_MS shl step).coerceAtMost(MAX_FAST_RETRY_MS))
                }
            }
        }
    }

    // ── 具体修复动作 ──

    private fun requestRebind(app: Context) {
        if (!ListenerRebinder.requestRebind(app)) {
            log(app, "requestRebind 调用失败（系统拒绝）")
        }
    }

    /** 组件被禁用时直接启用；返回是否做了这个修复 */
    private fun ensureComponentEnabled(app: Context): Boolean = try {
        val cn = ComponentName(app, ScheduleNotificationListener::class.java)
        val pm = app.packageManager
        if (pm.getComponentEnabledSetting(cn) ==
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        ) {
            pm.setComponentEnabledSetting(
                cn,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
            log(app, "发现监听组件被系统 / 优化器禁用，已重新启用并请求重绑")
            true
        } else {
            false
        }
    } catch (e: Throwable) {
        log(app, "检查监听组件状态失败：${e.javaClass.simpleName}")
        false
    }

    /** 解绑再重绑：清掉可能卡死的旧绑定 */
    private fun unbindAndRebind(app: Context) {
        val cn = ComponentName(app, ScheduleNotificationListener::class.java)
        try {
            NotificationListenerService.requestUnbind(cn)
            log(app, "已请求系统解除监听绑定，1s 后重新请求重绑")
        } catch (e: Throwable) {
            log(app, "requestUnbind 失败：${e.javaClass.simpleName}")
        }
        main.postDelayed({ requestRebind(app) }, 1_000L)
    }

    /**
     * 升级手段：禁用监听组件 → 600ms 后恢复原状态 → 1s 后 requestRebind。
     * `DONT_KILL_APP` 保证不会把我们自己的进程杀掉；每次开关至少间隔 8 分钟。
     */
    private fun toggleComponent(app: Context) {
        val p = prefs(app)
        val at = now()
        p.edit()
            .putLong(KEY_LAST_TOGGLE, at)
            .putInt(KEY_TOGGLES, p.getInt(KEY_TOGGLES, 0) + 1)
            .commit()
        val cn = ComponentName(app, ScheduleNotificationListener::class.java)
        val pm = app.packageManager
        val prev = try {
            pm.getComponentEnabledSetting(cn)
        } catch (_: Throwable) {
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        }
        try {
            pm.setComponentEnabledSetting(
                cn,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP
            )
            main.postDelayed({
                try {
                    val restore = if (prev == PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    } else {
                        prev
                    }
                    pm.setComponentEnabledSetting(cn, restore, PackageManager.DONT_KILL_APP)
                    log(app, "监听组件已重新启用（原状态=$prev），等待系统重绑")
                } catch (e: Throwable) {
                    log(app, "重新启用监听组件失败：${e.javaClass.simpleName}")
                }
                main.postDelayed({
                    requestRebind(app)
                    // 个别 ROM 开关组件时会顺手清掉授权：立刻提醒用户重新开启
                    if (!ListenerRebinder.hasNotificationAccess(app)) {
                        lastResult = STATE_NEEDS_USER
                        log(app, "警告：系统顺带清掉了通知使用权，已提醒用户重新授权")
                        ListenerRebinder.postAccessLostReminder(app)
                    }
                }, 800L)
            }, TOGGLE_HOLD_MS)
        } catch (e: Throwable) {
            log(app, "开关监听组件失败：${e.javaClass.simpleName}")
            requestRebind(app)
        }
    }

    // ── 小工具 ──

    private fun clearFailure(app: Context) {
        val p = prefs(app)
        if (p.getLong(KEY_FAIL_SINCE, 0L) != 0L || p.getInt(KEY_ATTEMPTS, 0) != 0) {
            p.edit()
                .putLong(KEY_FAIL_SINCE, 0L)
                .putInt(KEY_ATTEMPTS, 0)
                .apply()
        }
    }

    private fun atAge(at: Long): Long =
        if (at <= 0L) Long.MAX_VALUE else (now() - at).coerceAtLeast(0L)

    private fun componentStateName(app: Context): String = try {
        when (app.packageManager.getComponentEnabledSetting(
            ComponentName(app, ScheduleNotificationListener::class.java)
        )) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> "enabled"
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> "disabled"
            else -> "default"
        }
    } catch (_: Throwable) {
        "unknown"
    }

    private fun versionName(app: Context): String = try {
        app.packageManager.getPackageInfo(app.packageName, 0).versionName ?: "-"
    } catch (_: Throwable) {
        "-"
    }

    private fun ignoringBatteryOptimizations(app: Context): Boolean = try {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            true
        } else {
            val pm = app.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.isIgnoringBatteryOptimizations(app.packageName) ?: false
        }
    } catch (_: Throwable) {
        false
    }

    private fun backgroundRestricted(app: Context): Boolean = try {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            false
        } else {
            val am = app.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            am?.isBackgroundRestricted ?: false
        }
    } catch (_: Throwable) {
        false
    }

    private fun standbyBucket(app: Context): String = try {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            "-"
        } else {
            // ActivityManager.getAppStandbyBucket() 是隐藏 API，公开接口在 UsageStatsManager
            val usm = app.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            usm?.appStandbyBucket?.toString() ?: "-"
        }
    } catch (_: Throwable) {
        "-"
    }
}
