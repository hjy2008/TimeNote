package com.example.tasks_flutter

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import io.flutter.plugin.common.EventChannel

/**
 * 系统级通知监听服务：被动接收所有通知，抽取标题/正文/来源 App 后推给 Flutter。
 *
 * 低功耗关键：NotificationListenerService 是事件驱动的，只有通知到达时才回调，
 * 不轮询、不常驻唤醒 CPU。判定与提取逻辑全部在 Dart 侧完成。
 */
class ScheduleNotificationListener : NotificationListenerService() {

    companion object {
        @Volatile
        var eventSink: EventChannel.EventSink? = null
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
        if (title.isBlank() && text.isBlank()) return

        val map = hashMapOf<String, Any>(
            "id" to (sbn.key ?: System.currentTimeMillis().toString()),
            "packageName" to sbn.packageName,
            "appName" to appLabel(sbn.packageName),
            "title" to title,
            "text" to text,
            "timestamp" to sbn.postTime,
        )
        eventSink?.success(map)
    }

    private fun appLabel(pkg: String): String = try {
        val pm = packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    } catch (e: Exception) {
        pkg
    }
}
