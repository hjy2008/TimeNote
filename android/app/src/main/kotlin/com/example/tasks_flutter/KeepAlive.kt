package com.example.tasks_flutter

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log

/**
 * 通知监听「保活」总控。
 *
 * 三层保护，逐层兜底：
 * 1. **前台常驻服务**（[KeepAliveService]）：进程保持 FOREGROUND 优先级，最不容易
 *    被系统 / ROM 清理；用户可关；
 * 2. **断开即时重绑**：系统把监听服务解绑（[ScheduleNotificationListener.onListenerDisconnected]）
 *    时立刻 requestRebind，按 1s→2s→4s→8s 退避重试最多 8 次；
 * 3. **定时闹钟巡检**：15 分钟一次的 InexactRepeating 闹钟，进程早被杀掉时由广播
 *    拉起进程再 requestRebind（这是「App 完全没运行」时唯一的自愈入口）；手机重启 /
 *    App 更新后由 [BootReceiver] / [PackageReplacedReceiver] 重新排期。
 *
 * 以上任何一步失败都静默降级（国产 ROM 会拦截后台启动前台服务），不崩溃、不影响 App。
 */
object KeepAlive {
    private const val TAG = "MessageGuard"

    /// 用户开关（「设置 → 消息保障 → 后台常驻」），默认开启
    private const val PREF = "tasks_keep_alive"
    private const val KEY_ENABLED = "enabled"

    /// 定时巡检间隔：15 分钟（系统允许的 InexactRepeating 最短间隔也是 15 分钟）
    private const val ALARM_INTERVAL_MS = 15 * 60 * 1000L
    private const val ALARM_REQUEST_CODE = 9301

    private val main = Handler(Looper.getMainLooper())

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREF, Context.MODE_PRIVATE)

    fun isEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_ENABLED, true)

    fun isRunning(): Boolean = KeepAliveService.running

    /** 用户在设置页切换后台常驻 */
    fun setEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean(KEY_ENABLED, enabled).apply()
        if (enabled) {
            sync(context, fromForeground = true)
        } else {
            stop(context)
            cancelAlarm(context)
        }
    }

    /**
     * 按当前开关 / 授权状态对齐常驻服务：该开就开、该关就关。
     *
     * @param fromForeground 调用方是否处于前台（Activity 生命周期内）。
     *        只有前台可以调 startForegroundService（Android 12+ 限制），后台调用
     *        会失败并被静默捕获，等下次进前台再拉起。
     */
    fun sync(context: Context, fromForeground: Boolean) {
        val app = context.applicationContext
        if (!isEnabled(app) || !ListenerRebinder.hasNotificationAccess(app)) {
            stop(app)
            cancelAlarm(app)
            return
        }
        scheduleAlarm(app)
        if (KeepAliveService.running) return
        start(app, fromForeground = fromForeground)
    }

    /** 尝试拉起常驻服务（失败静默：后台启动限制 / ROM 拦截） */
    fun start(context: Context, fromForeground: Boolean) {
        val app = context.applicationContext
        if (!isEnabled(app) || !ListenerRebinder.hasNotificationAccess(app)) return
        if (KeepAliveService.running) return
        val intent = Intent(app, KeepAliveService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                app.startForegroundService(intent)
            } else {
                app.startService(intent)
            }
            Log.i(TAG, "已请求拉起后台常驻（前台调用=$fromForeground）")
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
        KeepAliveService.running = false
    }

    // ── 断开即时重绑（进程还活着时最有效的一层）──

    private var retryTask: Runnable? = null
    private var retryCount = 0

    /** 监听服务被系统解绑：立刻 requestRebind，并按退避持续重试直到连上 */
    fun onListenerDisconnected(context: Context) {
        if (retryTask != null) return
        val app = context.applicationContext
        retryCount = 0
        val task = object : Runnable {
            override fun run() {
                // 已连上 / 授权没了 / 用户关了常驻且进程要被回收 → 停止重试
                if (ListenerRebinder.isConnected() ||
                    !ListenerRebinder.hasNotificationAccess(app)
                ) {
                    retryTask = null
                    return
                }
                if (retryCount >= 8) {
                    Log.i(TAG, "断开重绑已尝试 8 次，交由定时巡检继续")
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

    // ── 定时巡检（进程被杀后唯一能自愈的一层）──

    fun scheduleAlarm(context: Context) {
        val app = context.applicationContext
        if (!isEnabled(app) || !ListenerRebinder.hasNotificationAccess(app)) return
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        try {
            am.setInexactRepeating(
                AlarmManager.ELAPSED_REALTIME,
                SystemClock.elapsedRealtime() + ALARM_INTERVAL_MS,
                ALARM_INTERVAL_MS,
                alarmIntent(app)
            )
        } catch (e: Throwable) {
            Log.w(TAG, "定时巡检排期失败：${e.javaClass.simpleName}")
        }
    }

    fun cancelAlarm(context: Context) {
        val app = context.applicationContext
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        try {
            am.cancel(alarmIntent(app))
        } catch (_: Throwable) {
            // 忽略
        }
    }

    private fun alarmIntent(context: Context): PendingIntent {
        val intent = Intent(context, KeepAliveAlarmReceiver::class.java).apply {
            action = KeepAliveAlarmReceiver.ACTION_TICK
        }
        return PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
