package com.example.tasks_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 15 分钟一次的保活巡检闹钟。
 *
 * 场景：App 彻底没在运行（进程被 ROM 清理 / 用户几个月没打开）。系统不会主动
 * 重连已经断掉的监听服务，所以只能靠自己排的闹钟把进程叫起来：
 * 1. 检查授权还在、监听却断了 → requestRebind（系统会重新绑定监听服务）；
 * 2. 常驻服务被清掉了 → 尝试重新拉起（Android 12+ 后台启动可能被系统拒绝，
 *    失败静默，等用户下次进 App 时 [KeepAlive.sync] 再拉）；
 * 3. 用户关掉了「后台常驻」→ 撤销闹钟，不再打扰。
 *
 * 用 InexactRepeating（非精确、可被系统批量对齐），15 分钟一次，耗电可忽略。
 */
class KeepAliveAlarmReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_TICK = "com.example.tasks_flutter.KEEP_ALIVE_TICK"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_TICK) return
        val app = context.applicationContext

        if (!KeepAlive.isEnabled(app)) {
            Log.i("MessageGuard", "定时巡检：后台常驻已关闭，撤销闹钟")
            KeepAlive.cancelAlarm(app)
            return
        }
        if (!ListenerRebinder.hasNotificationAccess(app)) {
            // 授权被系统清掉了：重绑没有意义，等用户重新授权
            return
        }

        if (!ListenerRebinder.isConnected()) {
            Log.i("MessageGuard", "定时巡检：通知监听未连接，请求系统重绑")
            ListenerRebinder.requestRebind(app)
            ListenerRebinder.rebindWithRetry(app, attempts = 3, intervalMs = 2_500L)
        }
        // 常驻服务若已被系统清掉，趁机在后台尝试重新拉起（可能被系统限制，失败静默）
        KeepAlive.start(app, fromForeground = false)
    }
}
