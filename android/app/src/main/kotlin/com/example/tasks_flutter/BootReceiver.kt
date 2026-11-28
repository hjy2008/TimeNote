package com.example.tasks_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 开机自愈：手机重启后恢复常驻服务 + 巡检 + 通知监听。
 *
 * 重启后系统一般会自动恢复通知监听（授权还在），但：
 * - 我们排的 AlarmManager 闹钟在重启后全部清空 → 必须重新排；
 *   JobScheduler 的持久任务由系统自动恢复（[KeepAlive.scheduleJob]），这里再补一次；
 * - 部分 ROM 重启后监听服务不会马上绑上，这里顺手 requestRebind 一次；
 * - 以前不直接拉起常驻服务，是因为怕 Android 12+ 的后台启动限制。
 *   实际上 `ACTION_BOOT_COMPLETED` 是官方豁免项（见 Android 文档
 *   「Exemptions from background start restrictions」），开机广播里可以合法
 *   startForegroundService，所以现在直接在开机时把常驻通知贴出来。
 *
 * 前提是系统允许把 BOOT_COMPLETED 送进来：vivo / 小米等要在系统设置里把
 * 「自启动」打开（消息保障页有直达入口），否则这层不会触发——不过
 * JobScheduler 持久任务、15 分钟巡检闹钟和「打开 App」仍是兜底。
 */
class BootReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val app = context.applicationContext
        Log.i("MessageGuard", "开机完成：恢复后台常驻 / 巡检 / 通知监听")

        if (!KeepAlive.isEnabled(app)) {
            KeepAlive.cancelAlarm(app)
            KeepAlive.cancelJob(app)
            return
        }
        // 重启后闹钟清空：重新排期；JobScheduler 持久任务也会自动恢复，这里幂等补一次
        KeepAlive.scheduleAlarm(app)
        KeepAlive.scheduleJob(app)
        if (ListenerRebinder.hasNotificationAccess(app)) {
            ListenerRebinder.rebindWithRetry(app, attempts = 2, intervalMs = 2_000L)
            // BOOT_COMPLETED 属于 Android 12+ 允许后台启动前台服务的豁免，
            // 直接拉起常驻服务，开机后就有静音常驻通知
            KeepAlive.start(app, fromForeground = false)
        }
    }
}
