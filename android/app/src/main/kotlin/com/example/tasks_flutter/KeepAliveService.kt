package com.example.tasks_flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * 后台常驻前台服务（保活）。
 *
 * [ScheduleNotificationListener] 虽然由系统绑定，但进程仍可能被杀：国产 ROM 的
 * 省电策略 / 内存回收 / 「清理后台」都可能把时笺进程干掉，进程一死通知监听就断，
 * 而且没有任何代码能立刻重连——用户表现为「用着用着就收不到通知了」。
 *
 * 解法是让进程长期处于 FOREGROUND 优先级（与正在播放音乐的 App 同级）：
 * 常驻服务 + 一条 IMPORTANCE_MIN 的静音通知（折叠在通知栏底部、无声音无震动、
 * 不显示角标），系统就不容易把它当「可回收缓存」清掉。
 *
 * 用户可在「设置 → 消息保障 → 后台常驻」关闭；关闭后服务立即停止并撤掉通知。
 * 服务是 START_STICKY：进程被系统杀掉后，内存允许时系统会重建它并重新贴上前台通知。
 */
class KeepAliveService : Service() {

    companion object {
        private const val TAG = "MessageGuard"
        const val CHANNEL_ID = "keep_alive_v1"
        const val NOTIFICATION_ID = 9201

        /** 服务是否正在运行（同一进程内读取；进程活着时服务才可能存在） */
        @Volatile
        var running: Boolean = false
            internal set
    }

    override fun onCreate() {
        super.onCreate()
        running = true
        // 常驻服务保证进程活着 → 巡检可以一直跑（断开后自动重绑直到连上）
        ListenerWatchdog.start(this)
        Log.i(TAG, "后台常驻服务已创建")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // 先贴上前台通知再判断开关：Android 要求 startForegroundService 后尽快
        // startForeground，若先 stopSelf 再返回可能触发系统异常。
        createChannel()
        try {
            // Android 14+ 的类型由 Manifest 的 foregroundServiceType 声明，
            // 这里不传 type 即可（传了反而要额外权限常量）。
            startForeground(NOTIFICATION_ID, buildNotification())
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
        // 服务被拉起时顺手做一次自愈：监听没连上就请求系统重绑
        if (!ListenerRebinder.isConnected()) {
            ListenerRebinder.requestRebind(this)
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        running = false
        Log.i(TAG, "后台常驻服务已停止")
        super.onDestroy()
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
        return builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle("时笺正在后台监听通知")
            .setContentText("点按返回 App · 可在「设置 → 消息保障」关闭后台常驻")
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setPriority(Notification.PRIORITY_MIN)
            .build()
    }
}
