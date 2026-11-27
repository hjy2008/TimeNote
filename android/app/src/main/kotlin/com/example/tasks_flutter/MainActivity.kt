package com.example.tasks_flutter

import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val eventChannelName = "tasks_flutter/notifications"
    private val methodChannelName = "tasks_flutter/notification_methods"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 通知事件流：把 NotificationListenerService 收到的通知转发给 Dart
        // （挂载时先补发离屏期间积压的通知，见 ScheduleNotificationListener.drain）
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ScheduleNotificationListener.attach(events, applicationContext)
                }

                override fun onCancel(arguments: Any?) {
                    ScheduleNotificationListener.eventSink = null
                }
            })

        // 方法通道：跳转通知使用权授权页
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openNotificationAccessSettings" -> {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(null)
                    }
                    "isNotificationAccessEnabled" -> {
                        val enabled = Settings.Secure.getString(
                            contentResolver,
                            "enabled_notification_listeners"
                        ).orEmpty()
                        val own = ComponentName(
                            this,
                            ScheduleNotificationListener::class.java
                        ).flattenToString()
                        result.success(enabled.split(":").any {
                            it == own || it.startsWith("$packageName/")
                        })
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
