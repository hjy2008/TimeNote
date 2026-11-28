package com.example.tasks_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * App 更新完成后的自愈入口。
 *
 * 部分 ROM（以及新版 Android）在覆盖安装后不会自动把
 * [ScheduleNotificationListener] 重新绑回系统：用户看到的现象就是
 * 「更新后收不到通知，得去设置里把通知使用权关掉再打开」。
 *
 * 这里在 ACTION_MY_PACKAGE_REPLACED 之后主动 requestRebind；
 * 覆盖安装会杀掉常驻服务、清掉闹钟和 JobScheduler 任务，所以同时重新排期；
 * `ACTION_MY_PACKAGE_REPLACED` 也是 Android 12+ 允许后台启动前台服务的豁免项，
 * 顺手把常驻服务拉回来。
 * 如果检查到授权真的被系统清掉了（而不是没绑上），发通知引导用户重新开启。
 */
class PackageReplacedReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val app = context.applicationContext

        if (ListenerRebinder.hasNotificationAccess(app)) {
            Log.i("MessageGuard", "App 更新完成：主动重绑通知监听 + 恢复后台常驻")
            // 覆盖安装会杀掉常驻服务、清掉定时闹钟和任务：重新排期并尝试拉起
            KeepAlive.scheduleAlarm(app)
            KeepAlive.scheduleJob(app)
            KeepAlive.start(app, fromForeground = false)
            val pending = goAsync()
            var finished = false
            fun finish() {
                if (finished) return
                finished = true
                try {
                    pending.finish()
                } catch (_: Exception) {
                    // 已结束则忽略
                }
            }
            ListenerRebinder.rebindWithRetry(app, attempts = 3, intervalMs = 1_800L) {
                finish()
            }
            // 兜底：广播 goAsync 不能拖太久
            Handler(Looper.getMainLooper()).postDelayed({ finish() }, 8_000)
        } else if (ListenerRebinder.wasGranted(app) ||
            ListenerRebinder.hadNotificationHistory(app)
        ) {
            // 授权被系统清掉了（2.6.0 升级上来时没有 was_granted 记录，用通知历史推断）
            Log.i("MessageGuard", "App 更新后通知使用权已被系统关闭，提醒重新授权")
            ListenerRebinder.postAccessLostReminder(app)
        }
    }
}
