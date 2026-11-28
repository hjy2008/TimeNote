package com.example.tasks_flutter

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log

/**
 * 后台常驻前台服务（保活）。2.14.0 起运行在**独立进程** `:keepalive`。
 *
 * [ScheduleNotificationListener] 虽然由系统绑定，但进程仍可能被杀：国产 ROM 的
 * 省电策略 / 内存回收 / 「清理后台」都可能把时笺进程干掉，进程一死通知监听就断，
 * 而且没有任何代码能立刻重连——用户表现为「用着用着就收不到通知了」。
 *
 * 2.13.0 的常驻服务和主界面同进程，用户从最近任务划掉时笺时会被一起移除。
 * 2.14.0 把它放进独立进程后，划掉主界面只杀主进程，常驻服务、常驻通知、
 * 巡检逻辑都还在；主进程的通知监听掉了，由本服务的 watchdog 在 1 分钟内
 * requestRebind 把主进程/监听重新叫起来。
 *
 * 服务还负责：
 * - 每 20s 写「服务心跳」文件，主进程据此判断是否常驻中；
 * - 监听主进程写的「监听心跳」，过期（进程死了/监听断了）就请求系统重绑；
 * - 被系统杀掉时排「15 秒快速复活」+「15 分钟巡检」+ JobScheduler 持久任务。
 *
 * 用户可在「设置 → 消息保障 → 后台常驻」关闭；关闭后服务立即停止并撤掉通知。
 */
class KeepAliveService : Service() {

    companion object {
        private const val TAG = "MessageGuard"
        const val CHANNEL_ID = "keep_alive_v1"
        const val NOTIFICATION_ID = 9201

        /**
         * 本进程内服务是否在跑。
         * 主进程 UI 不要用它（跨进程看不到静态变量），请用
         * [KeepAlive.isRunning]（心跳文件 + ActivityManager）。
         */
        @Volatile
        var running: Boolean = false
            internal set
    }

    private val watchdog = Handler(Looper.getMainLooper())
    private var lastRebindAt = 0L

    /// 上次补正常驻通知的时间（60s 内最多补一次，避免反复 startForeground）
    private var lastRepostAt = 0L

    private val tick = object : Runnable {
        override fun run() {
            val ctx = this@KeepAliveService
            if (!KeepAlive.isEnabled(ctx) || !ListenerRebinder.hasNotificationAccess(ctx)) {
                // 用户关了常驻 / 授权没了：巡检自然停止
                stopSelf()
                return
            }
            KeepAlive.writeServiceHeartbeat(ctx)
            // 2.14.1：常驻通知被 ROM 清掉（清理通知栏 / 从最近任务划掉等）时自动补回
            ensureNotificationVisible()
            if (KeepAlive.listenerStale(ctx)) {
                val now = SystemClock.elapsedRealtime()
                if (now - lastRebindAt > KeepAlive.rebindCooldownMs()) {
                    lastRebindAt = now
                    Log.i(TAG, "常驻巡检：监听心跳过期，请求系统重绑")
                    ListenerRebinder.requestRebind(ctx)
                }
            }
            watchdog.postDelayed(this, KeepAlive.SERVICE_HEARTBEAT_MS)
        }
    }

    override fun onCreate() {
        super.onCreate()
        running = true
        Log.i(TAG, "后台常驻服务已创建（:keepalive 独立进程）")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // 先贴上前台通知再判断开关：Android 要求 startForegroundService 后尽快
        // startForeground，若先 stopSelf 再返回可能触发系统异常。
        createChannel()
        try {
            // Android 14+ 的类型由 Manifest 的 foregroundServiceType 声明，
            // 这里不传 type 即可（传了反而要额外权限常量）。
            startForeground(NOTIFICATION_ID, buildNotification())
            lastRepostAt = SystemClock.elapsedRealtime()
        } catch (e: Throwable) {
            Log.w(TAG, "后台常驻 startForeground 失败：${e.javaClass.simpleName}")
            stopSelf()
            return START_NOT_STICKY
        }
        // 开关关闭 / 授权没了：撤掉常驻
        if (!KeepAlive.isEnabled(this) ||
            !ListenerRebinder.hasNotificationAccess(this)
        ) {
            stopSelf()
            return START_NOT_STICKY
        }
        KeepAlive.scheduleAlarm(this)
        KeepAlive.scheduleJob(this)
        KeepAlive.writeServiceHeartbeat(this)
        // 服务被拉起时顺手自愈一次：监听心跳过期就请求系统重绑
        if (KeepAlive.listenerStale(this)) {
            ListenerRebinder.requestRebind(this)
        }
        startWatchdog()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * 从最近任务划掉时回调：本服务在独立进程，正常情况下不受影响；
     * 但有 ROM 会在划掉任务时把该 App 的常驻通知一起清掉（服务却还活着），
     * 所以这里先**立刻重贴一次通知**，再补排复活兜底。
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (KeepAlive.isEnabled(this)) {
            Log.i(TAG, "最近任务被划掉：重贴常驻通知 + 保持服务运行")
            repostForeground()
            KeepAlive.scheduleAlarm(this)
            KeepAlive.scheduleJob(this)
            KeepAlive.scheduleQuickRevive(this, 5_000L)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        running = false
        watchdog.removeCallbacksAndMessages(null)
        if (KeepAlive.isEnabled(this)) {
            // 被系统 / ROM 杀掉：15 秒快速复活 + 15 分钟巡检 + 持久任务兜底
            KeepAlive.scheduleAlarm(this)
            KeepAlive.scheduleJob(this)
            KeepAlive.scheduleQuickRevive(this, 15_000L)
        }
        Log.i(TAG, "后台常驻服务已停止")
        super.onDestroy()
    }

    private fun startWatchdog() {
        watchdog.removeCallbacks(tick)
        watchdog.postDelayed(tick, KeepAlive.SERVICE_HEARTBEAT_MS)
    }

    // ── 常驻通知自愈（2.14.1）──

    /**
     * 常驻通知是否还在通知栏：
     * - 用户把渠道设为「关闭」/ 系统没给通知权限时，重贴也没用，直接当正常跳过；
     * - 否则用 [NotificationManager.getActiveNotifications] 查本 App 有没有我们的常驻通知
     *   （API 23+ 只返回本 App 自己的通知，不需要额外权限）。
     */
    private fun isNotificationActive(): Boolean = try {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = nm.getNotificationChannel(CHANNEL_ID)
            if (channel != null && channel.importance == NotificationManager.IMPORTANCE_NONE) {
                return true
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return true
        }
        nm.activeNotifications.any { it.id == NOTIFICATION_ID }
    } catch (_: Throwable) {
        // 查询失败时不折腾，避免误判后反复重贴
        true
    }

    /** 通知丢了就重新 startForeground 贴回去（60s 内最多一次） */
    private fun ensureNotificationVisible() {
        if (isNotificationActive()) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastRepostAt < 60_000L) return
        lastRepostAt = now
        Log.i(TAG, "常驻通知不见了（清通知栏 / ROM 清理），重新贴回前台通知")
        repostForeground()
    }

    /** 重贴常驻通知：服务本来就是前台服务，再调一次 startForeground 只是刷新同一条通知 */
    private fun repostForeground() {
        try {
            startForeground(NOTIFICATION_ID, buildNotification())
            lastRepostAt = SystemClock.elapsedRealtime()
            KeepAlive.writeServiceHeartbeat(this)
        } catch (e: Throwable) {
            Log.w(TAG, "重新贴常驻通知失败：${e.javaClass.simpleName}")
        }
    }

    // ── 通知 ──

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "后台常驻",
            NotificationManager.IMPORTANCE_MIN
        ).apply {
            description = "保持时笺在后台接收通知；可在设置 → 消息保障里关闭"
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        nm.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val launch = Intent(this, MainActivity::class.java).addFlags(
            Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        )
        val contentIntent = PendingIntent.getActivity(
            this,
            NOTIFICATION_ID,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // 立即显示到前台服务区，不延迟 10s（部分 ROM 会一直藏着）
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle("时笺正在后台监听通知")
            .setContentText("点按返回 App · 从最近任务划掉时笺也不会断")
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setPriority(Notification.PRIORITY_MIN)
            .build()
    }
}
