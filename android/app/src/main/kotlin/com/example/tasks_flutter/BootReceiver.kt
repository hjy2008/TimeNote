package com.example.tasks_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 开机自愈：手机重启后重新排期「保活巡检闹钟」。
 *
 * 重启后系统一般会自动恢复通知监听（授权还在），但：
 * - 我们排的 AlarmManager 闹钟在重启后全部清空 → 必须重新排；
 * - 部分 ROM 重启后监听服务不会马上绑上，这里顺手 requestRebind 一次。
 *
 * 常驻服务不在这里直接拉起（Android 12+ 对开机广播后台启动前台服务有限制，
 * 失败会抛异常）——闹钟巡检会在需要时尝试，用户打开 App 时也一定会上。
 */
class BootReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val app = context.applicationContext
        Log.i("MessageGuard", "开机完成：恢复保活巡检")
        KeepAlive.scheduleAlarm(app)
        if (ListenerRebinder.hasNotificationAccess(app)) {
            ListenerRebinder.rebindWithRetry(app, attempts = 2, intervalMs = 2_000L)
        }
    }
}
