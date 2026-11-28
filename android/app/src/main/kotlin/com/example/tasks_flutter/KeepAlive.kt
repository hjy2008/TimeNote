package com.example.tasks_flutter

import android.app.ActivityManager
import android.app.AlarmManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.io.File

/**
 * 通知监听「保活」总控（2.14.0：常驻服务搬到独立进程 `:keepalive`）。
 *
 * 2.13.0 的方案有一个硬伤：常驻服务跟主界面在同一个进程，用户从最近任务里
 * **划掉时笺** 时，整个任务（含常驻服务）一起被移除，常驻通知跟着消失，
 * 通知监听也断掉。2.14.0 把 [KeepAliveService] 挪进独立进程：
 * 划掉最近任务只会杀掉主界面进程，`:keepalive` 进程里的前台服务、
 * 常驻通知和巡检逻辑都还在。
 *
 * 现在一共五层，逐层兜底：
 * 1. **独立进程前台常驻服务**（[KeepAliveService]，进程 `:keepalive`）：
 *    从最近任务划掉主界面不受影响；进程被杀时系统按 START_STICKY 重建；
 * 2. **断开即时重绑**：系统解绑监听时立刻 requestRebind，1s→8s 退避；
 * 3. **常驻服务内置巡检**（[KeepAliveService] 的 watchdog）：每 20s 写一次
 *    服务心跳；主进程通知监听每 15s 写一次监听心跳，心跳过期（>60s）说明
 *    主进程没了或监听断了，立刻 requestRebind（系统会重新拉起主进程绑定监听），
 *    把「进程被杀 → 收不到通知」的恢复时间从 15 分钟压到 1 分钟以内；
 * 4. **15 分钟巡检闹钟 + 15 秒快速复活**：进程被杀后由 AlarmManager 拉起
 *    `:keepalive` 进程，补一次 requestRebind / 尝试重新拉起常驻服务；
 * 5. **JobScheduler 持久任务 + 开机 / 更新自愈**：persisted 周期任务在重启后
 *    由系统自动恢复，再叠 [BootReceiver] / [PackageReplacedReceiver] 的重绑。
 *
 * 跨进程状态不能用 SharedPreferences（有进程内缓存），所以开关 / 心跳都用
 * `filesDir` 下的小文件传递：主进程写、`:keepalive` 进程读，两边都能立刻看到。
 *
 * 以上任何一步失败都静默降级（国产 ROM / Android 12+ 会拦截后台启动前台服务），
 * 不崩溃、不影响 App。
 */
object KeepAlive {
    private const val TAG = "MessageGuard"

    /// 用户开关（「设置 → 消息保障 → 后台常驻」），默认开启
    private const val PREF = "tasks_keep_alive"
    private const val KEY_ENABLED = "enabled"

    // ── 跨进程状态文件（filesDir 下，主进程与 :keepalive 进程共用）──
    private const val FILE_ENABLED = "keepalive_enabled"
    private const val FILE_SERVICE_HB = "keepalive_service.hb"
    private const val FILE_LISTENER_HB = "keepalive_listener.hb"

    /// 定时巡检间隔：15 分钟（系统允许的周期任务 / 重复闹钟最短间隔也是 15 分钟）
    private const val ALARM_INTERVAL_MS = 15 * 60 * 1000L
    private const val ALARM_REQUEST_CODE = 9301
    private const val REVIVE_REQUEST_CODE = 9302
    private const val JOB_ID = 9401

    /// 常驻服务心跳间隔（服务自己写）与判活阈值
    const val SERVICE_HEARTBEAT_MS = 20_000L
    private const val SERVICE_STALE_MS = 75_000L

    /// 通知监听心跳间隔（主进程写）与掉线判定阈值
    const val LISTENER_HEARTBEAT_MS = 15_000L
    private const val LISTENER_STALE_MS = 60_000L

    /// 监听重绑的最小间隔（常驻服务巡检用，避免频繁打扰系统）
    private const val REBIND_COOLDOWN_MS = 45_000L

    private val main = Handler(Looper.getMainLooper())

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREF, Context.MODE_PRIVATE)

    private fun file(context: Context, name: String): File =
        File(context.applicationContext.filesDir, name)

    // ── 开关：文件是权威来源（跨进程），SharedPreferences 只做老版本兼容 ──

    fun isEnabled(context: Context): Boolean {
        val app = context.applicationContext
        val f = file(app, FILE_ENABLED)
        if (f.exists()) {
            return try {
                f.readText().trim() != "0"
            } catch (_: Throwable) {
                true
            }
        }
        return prefs(app).getBoolean(KEY_ENABLED, true)
    }

    /// 用户在设置页切换后台常驻（主进程调用；写文件后 :keepalive 进程立刻能看到）
    fun setEnabled(context: Context, enabled: Boolean) {
        val app = context.applicationContext
        try {
            prefs(app).edit().putBoolean(KEY_ENABLED, enabled).commit()
            file(app, FILE_ENABLED).writeText(if (enabled) "1" else "0")
        } catch (_: Throwable) {
            // 状态记忆失败不影响本次开关
        }
        if (enabled) {
            sync(app, fromForeground = true)
        } else {
            stop(app)
        }
    }

    // ── 跨进程心跳 ──

    fun writeServiceHeartbeat(context: Context) = writeHeartbeat(context, FILE_SERVICE_HB)

    fun writeListenerHeartbeat(context: Context) = writeHeartbeat(context, FILE_LISTENER_HB)

    fun clearListenerHeartbeat(context: Context) {
        try {
            file(context, FILE_LISTENER_HB).delete()
        } catch (_: Throwable) {
            // 忽略
        }
    }

    /** 主进程的通知监听是否「过期」：进程被杀或系统解绑都会让心跳停更 */
    fun listenerStale(context: Context): Boolean =
        heartbeatAge(context, FILE_LISTENER_HB) > LISTENER_STALE_MS

    fun rebindCooldownMs(): Long = REBIND_COOLDOWN_MS

    private fun writeHeartbeat(context: Context, name: String) {
        try {
            val f = file(context, name)
            if (!f.exists()) f.createNewFile()
            f.setLastModified(System.currentTimeMillis())
        } catch (_: Throwable) {
            // 心跳写失败只影响自愈判定，不影响功能
        }
    }

    private fun heartbeatAge(context: Context, name: String): Long {
        val f = file(context, name)
        if (!f.exists()) return Long.MAX_VALUE
        val at = f.lastModified()
        if (at <= 0L) return Long.MAX_VALUE
        return (System.currentTimeMillis() - at).coerceAtLeast(0L)
    }

    // ── 服务状态查询（主进程 UI 用；:keepalive 进程实例判断也走这里）──

    /**
     * 常驻服务是否在跑：心跳新鲜（<75s）或 ActivityManager 能看到服务都算。
     * Android 8+ 的 getRunningServices 只返回本 App 自己的服务，够用。
     */
    fun isRunning(context: Context): Boolean {
        val app = context.applicationContext
        if (heartbeatAge(app, FILE_SERVICE_HB) < SERVICE_STALE_MS) return true
        return try {
            val am = app.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                ?: return false
            @Suppress("DEPRECATION")
            am.getRunningServices(Int.MAX_VALUE).any {
                it.service.packageName == app.packageName &&
                    it.service.className == KeepAliveService::class.java.name
            }
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * 按当前开关 / 授权状态对齐常驻服务：该开就开、该关就关。
     *
     * @param fromForeground 调用方是否处于前台（Activity 生命周期内）。
     *        只有前台（或命中 Android 的豁免条件）才能 startForegroundService，
     *        后台调用会失败并被静默捕获，等下次进前台 / 巡检闹钟再拉起。
     */
    fun sync(context: Context, fromForeground: Boolean) {
        val app = context.applicationContext
        if (!isEnabled(app) || !ListenerRebinder.hasNotificationAccess(app)) {
            stop(app)
            return
        }
        scheduleAlarm(app)
        scheduleJob(app)
        start(app, fromForeground)
    }

    /**
     * 尝试拉起 / 刷新常驻服务（失败静默：后台启动限制 / ROM 拦截）。
     *
     * 2.14.1 起**不再因为 isRunning 为 true 就跳过**：常驻服务可能还活着，但常驻通知
     * 被 ROM 清掉了（从最近任务划掉时笺、清理通知栏、系统重启通知栏等）——此时
     * 只看「服务是否在跑」会误判成正常，用户进 App 时通知就一直不回来。
     * 现在每次进前台 / 巡检都照常发一次 startForegroundService，服务收到 intent
     * 会重新 startForeground，把常驻通知补回去；服务已经在跑时这只是幂等刷新。
     */
    fun start(context: Context, fromForeground: Boolean) {
        val app = context.applicationContext
        if (!isEnabled(app) || !ListenerRebinder.hasNotificationAccess(app)) return
        val intent = Intent(app, KeepAliveService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                app.startForegroundService(intent)
            } else {
                app.startService(intent)
            }
            Log.i(TAG, "已请求拉起 / 刷新后台常驻（前台调用=$fromForeground）")
        } catch (e: Throwable) {
            // ForegroundServiceStartNotAllowedException（Android 12+）等：不崩溃
            Log.w(TAG, "拉起后台常驻失败：${e.javaClass.simpleName}")
        }
    }

    fun stop(context: Context) {
        val app = context.applicationContext
        try {
            app.stopService(Intent(app, KeepAliveService::class.java))
        } catch (_: Throwable) {
            // 忽略
        }
        cancelAlarm(app)
        cancelJob(app)
    }

    // ── 断开即时重绑（主进程还活着时最有效的一层）──

    private var retryTask: Runnable? = null
    private var retryCount = 0

    /** 监听服务被系统解绑：立刻 requestRebind，并按退避持续重试直到连上 */
    fun onListenerDisconnected(context: Context) {
        if (retryTask != null) return
        val app = context.applicationContext
        retryCount = 0
        val task = object : Runnable {
            override fun run() {
                // 已连上 / 授权没了 → 停止重试
                if (ListenerRebinder.isConnected() ||
                    !ListenerRebinder.hasNotificationAccess(app)
                ) {
                    retryTask = null
                    return
                }
                if (retryCount >= 8) {
                    Log.i(TAG, "断开重绑已尝试 8 次，交由常驻巡检继续")
                    retryTask = null
                    return
                }
                retryCount++
                ListenerRebinder.requestRebind(app)
                val delay = when (retryCount) {
                    1 -> 1_000L
                    2 -> 2_000L
                    3 -> 4_000L
                    else -> 8_000L
                }
                main.postDelayed(this, delay)
            }
        }
        retryTask = task
        Log.i(TAG, "通知监听断开：开始自动重绑")
        main.post(task)
    }

    /** 监听重新连上：取消退避重试 */
    fun onListenerConnected() {
        retryTask?.let { main.removeCallbacks(it) }
        retryTask = null
        retryCount = 0
    }

    // ── 巡检 / 快速复活（进程被杀后能自愈的几层）──

    /**
     * 保活巡检的统一入口：闹钟 / JobScheduler / 开机 / 更新 / 服务复活都走这里。
     * 顺序：对齐开关 → 补排闹钟和任务 → 监听心跳过期就重绑 → 尽量拉回常驻服务。
     */
    fun ensureAlive(context: Context) {
        val app = context.applicationContext
        if (!isEnabled(app)) {
            cancelAlarm(app)
            cancelJob(app)
            stop(app)
            return
        }
        scheduleAlarm(app)
        scheduleJob(app)
        if (!ListenerRebinder.hasNotificationAccess(app)) return
        if (listenerStale(app)) {
            Log.i(TAG, "保活巡检：通知监听心跳过期，请求系统重绑")
            ListenerRebinder.requestRebind(app)
            ListenerRebinder.rebindWithRetry(app, attempts = 2, intervalMs = 2_000L)
        }
        // 常驻服务若已被清理，趁机尝试重新拉起（Android 12+ 后台可能被拒，失败静默）
        start(app, fromForeground = false)
    }

    fun scheduleAlarm(context: Context) {
        val app = context.applicationContext
        if (!isEnabled(app) || !ListenerRebinder.hasNotificationAccess(app)) return
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        try {
            am.setInexactRepeating(
                // 用 WAKEUP 版本：进程被杀、CPU 休眠时也要能把巡检广播送进来
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + ALARM_INTERVAL_MS,
                ALARM_INTERVAL_MS,
                alarmIntent(app)
            )
        } catch (e: Throwable) {
            Log.w(TAG, "定时巡检排期失败：${e.javaClass.simpleName}")
        }
    }

    /** 进程刚被杀时补一次单次闹钟（Android 12+ 的 Doze 也允许触发） */
    fun scheduleQuickRevive(context: Context, delayMs: Long = 15_000L) {
        val app = context.applicationContext
        if (!isEnabled(app)) return
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        try {
            am.setAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + delayMs,
                reviveIntent(app)
            )
        } catch (_: Throwable) {
            // 忽略
        }
    }

    fun cancelAlarm(context: Context) {
        val app = context.applicationContext
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        try {
            am.cancel(alarmIntent(app))
            am.cancel(reviveIntent(app))
        } catch (_: Throwable) {
            // 忽略
        }
    }

    /**
     * JobScheduler 周期任务：比 AlarmManager 更受 ROM 待见，且 setPersisted(true)
     * 后重启手机由系统自动恢复（不依赖开机广播是否被 ROM 拦截）。
     */
    fun scheduleJob(context: Context) {
        val app = context.applicationContext
        if (!isEnabled(app)) return
        val js = app.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                js.getPendingJob(JOB_ID) != null
            ) {
                return
            }
            val job = JobInfo.Builder(
                JOB_ID,
                ComponentName(app, KeepAliveJobService::class.java)
            )
                .setPeriodic(ALARM_INTERVAL_MS)
                .setPersisted(true)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_NONE)
                .build()
            js.schedule(job)
        } catch (e: Throwable) {
            Log.w(TAG, "保活任务排期失败：${e.javaClass.simpleName}")
        }
    }

    fun cancelJob(context: Context) {
        val app = context.applicationContext
        val js = app.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
        try {
            js.cancel(JOB_ID)
        } catch (_: Throwable) {
            // 忽略
        }
    }

    private fun alarmIntent(context: Context): PendingIntent = broadcast(
        context,
        KeepAliveAlarmReceiver.ACTION_TICK,
        ALARM_REQUEST_CODE
    )

    private fun reviveIntent(context: Context): PendingIntent = broadcast(
        context,
        KeepAliveAlarmReceiver.ACTION_REVIVE,
        REVIVE_REQUEST_CODE
    )

    private fun broadcast(context: Context, action: String, requestCode: Int): PendingIntent {
        val intent = Intent(context, KeepAliveAlarmReceiver::class.java).apply {
            this.action = action
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
