package com.example.tasks_flutter

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 「成功添加日程」通知上的按钮：用户标签（最多 3 个，点按即改标签）+ 删除。
 *
 * 不拉起 App：先把动作写进 [PendingScheduleActionStore] 队列，收起这条通知，
 * 再给本进程发一个广播——App 正在运行时 MainActivity 立刻让 Dart 消费队列并刷新列表；
 * App 没在运行时，下次启动由 Dart 消费。
 */
class ScheduleActionReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_SET_PRIORITY = "com.example.tasks_flutter.SET_PRIORITY"

        /// 通知上的「删除」：把这条错加的日程移进回收站
        const val ACTION_DELETE = "com.example.tasks_flutter.DELETE_SCHEDULE"

        /// 动作入队后发给 App 进程（运行中 → 立刻消费；没运行 → 下次启动消费）
        const val ACTION_APPLIED = "com.example.tasks_flutter.SCHEDULE_ACTION_APPLIED"

        const val EXTRA_ID = "schedule_id"
        const val EXTRA_PRIORITY = "schedule_priority"
        const val EXTRA_TAG_ID = "schedule_tag_id"
        const val EXTRA_NOTIF_ID = "notification_id"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra(EXTRA_ID) ?: return
        when (intent.action) {
            ACTION_SET_PRIORITY -> PendingScheduleActionStore.enqueueTag(
                context,
                id,
                intent.getStringExtra(EXTRA_TAG_ID),
                intent.getIntExtra(EXTRA_PRIORITY, 0)
            )
            ACTION_DELETE -> PendingScheduleActionStore.enqueueDelete(context, id)
            else -> return
        }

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
