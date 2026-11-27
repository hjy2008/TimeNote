package com.example.tasks_flutter

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 「成功添加日程」通知上的三个按钮（紧急 / 中等 / 一般）。
 *
 * 不拉起 App：先把优先级写进 [PendingPriorityStore] 队列，收起这条通知，
 * 再给本进程发一个广播——App 正在运行时 MainActivity 立刻让 Dart 消费队列并刷新列表；
 * App 没在运行时，下次启动由 Dart 消费。
 */
class PriorityActionReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_SET_PRIORITY = "com.example.tasks_flutter.SET_PRIORITY"
        const val ACTION_APPLIED = "com.example.tasks_flutter.PRIORITY_APPLIED"
        const val EXTRA_ID = "schedule_id"
        const val EXTRA_PRIORITY = "schedule_priority"
        const val EXTRA_NOTIF_ID = "notification_id"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_SET_PRIORITY) return
        val id = intent.getStringExtra(EXTRA_ID) ?: return
        val priority = intent.getIntExtra(EXTRA_PRIORITY, 0)
        PendingPriorityStore.enqueue(context, id, priority)

        // App 正在运行 → 让 Dart 立刻消费；没在运行 → 下次启动消费
        context.sendBroadcast(
            Intent(ACTION_APPLIED).setPackage(context.packageName)
        )

        val notifId = intent.getIntExtra(EXTRA_NOTIF_ID, Int.MIN_VALUE)
        if (notifId != Int.MIN_VALUE) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            nm.cancel(notifId)
        }
    }
}
