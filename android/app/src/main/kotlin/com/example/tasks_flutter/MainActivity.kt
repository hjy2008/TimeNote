package com.example.tasks_flutter

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        /// 点「更新后需要重新开启通知使用权」通知时带上的标记，进入 App 后直接跳授权页
        const val EXTRA_OPEN_NOTIFICATION_ACCESS = "open_notification_access"
    }

    private val eventChannelName = "tasks_flutter/notifications"
    private val methodChannelName = "tasks_flutter/notification_methods"

    private val addedChannelId = "schedule_added"

    private var methodChannel: MethodChannel? = null
    private var appliedReceiver: BroadcastReceiver? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // App 运行期间持续巡检通知监听服务，未连接就自动重连直到成功
        ListenerWatchdog.start(applicationContext)
        handleOpenNotificationAccess(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleOpenNotificationAccess(intent)
    }

    override fun onResume() {
        super.onResume()
        // 已授权但监听没连上（App 更新后常见）：静默请求系统重绑，用户不用再去开关一次
        ListenerRebinder.healIfNeeded(this)
    }

    /** 从「通知使用权被关闭」提醒通知进来时，直接打开系统授权页 */
    private fun handleOpenNotificationAccess(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_OPEN_NOTIFICATION_ACCESS, false) != true) return
        intent.removeExtra(EXTRA_OPEN_NOTIFICATION_ACCESS)
        try {
            startActivity(
                Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (_: Exception) {
            // 打开失败时留在 App 内，「消息保障」页有手动入口
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createNotificationChannel()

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

        val channel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
        methodChannel = channel

        // 通知按钮把优先级写进队列后发广播：App 在跑时让 Dart 立刻消费
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                methodChannel?.invokeMethod("onPriorityAction", null)
            }
        }
        appliedReceiver = receiver
        val filter = IntentFilter(PriorityActionReceiver.ACTION_APPLIED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receiver, filter)
        }

        // 方法通道：通知权限、添加日程通知、优先级按钮回调、授权页跳转
        channel.setMethodCallHandler { call, result ->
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
                "hasNotificationPermission" -> result.success(hasPostNotificationPermission())
                "requestNotificationPermission" -> {
                    requestPostNotificationPermission()
                    result.success(hasPostNotificationPermission())
                }
                "showScheduleAdded" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(args != null && showScheduleAdded(args))
                }
                "consumePendingPriorityActions" ->
                    result.success(PendingPriorityStore.consume(this))
                else -> result.notImplemented()
            }
        }

        // 消息保障：自启动 / 关联启动 / 后台白名单（独立 MethodChannel）
        MessageGuard.register(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        // 通知权限刚授予：告诉 Dart，让它把刚才没发出去的那条通知补发一次
        if (requestCode == 1001 && hasPostNotificationPermission()) {
            methodChannel?.invokeMethod("onNotificationPermissionGranted", null)
        }
    }

    override fun onDestroy() {
        val receiver = appliedReceiver
        appliedReceiver = null
        if (receiver != null) {
            try {
                unregisterReceiver(receiver)
            } catch (_: IllegalArgumentException) {
                // 没注册成功时忽略
            }
        }
        methodChannel = null
        super.onDestroy()
    }

    // ── 通知权限（Android 13+） ──

    private fun hasPostNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestPostNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (hasPostNotificationPermission()) return
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
    }

    // ── 「成功添加日程」通知 ──

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(addedChannelId) != null) return
        val channel = NotificationChannel(
            addedChannelId,
            "日程添加提醒",
            NotificationManager.IMPORTANCE_DEFAULT
        )
        channel.description = "成功添加日程后提醒，可直接设置优先级"
        nm.createNotificationChannel(channel)
    }

    /**
     * 标题固定为「成功添加日程」，正文列出该日程的标题 / 时间 / 地点，
     * 并带「紧急 / 中等 / 一般」三个按钮直接改优先级。
     * 返回是否真的发出（无通知权限时返回 false，Dart 侧会去申请权限）。
     */
    private fun showScheduleAdded(args: Map<*, *>): Boolean {
        if (!hasPostNotificationPermission()) return false
        val id = args["id"] as? String ?: return false
        val title = args["title"] as? String ?: ""
        val time = args["time"] as? String ?: "时间待定"
        val location = args["location"] as? String ?: ""

        val collapsed = buildString {
            append(title)
            append(" · ").append(time)
            if (location.isNotEmpty()) append(" · ").append(location)
        }
        val expanded = buildString {
            append("标题：").append(title)
            append("\n时间：").append(time)
            append("\n地点：").append(if (location.isEmpty()) "未填写" else location)
        }

        val notifId = id.hashCode()
        val contentIntent = PendingIntent.getActivity(
            this,
            notifId,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, addedChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle("成功添加日程")
            .setContentText(collapsed)
            .setStyle(Notification.BigTextStyle().bigText(expanded))
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setCategory(Notification.CATEGORY_STATUS)
            .addAction(priorityAction(id, notifId, SchedulePriorityIndex.HIGH, "紧急"))
            .addAction(priorityAction(id, notifId, SchedulePriorityIndex.MEDIUM, "中等"))
            .addAction(priorityAction(id, notifId, SchedulePriorityIndex.LOW, "一般"))

        return try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(notifId, builder.build())
            true
        } catch (_: SecurityException) {
            false
        }
    }

    private fun priorityAction(
        scheduleId: String,
        notifId: Int,
        priority: Int,
        label: String
    ): Notification.Action {
        val intent = Intent(this, PriorityActionReceiver::class.java).apply {
            action = PriorityActionReceiver.ACTION_SET_PRIORITY
            putExtra(PriorityActionReceiver.EXTRA_ID, scheduleId)
            putExtra(PriorityActionReceiver.EXTRA_PRIORITY, priority)
            putExtra(PriorityActionReceiver.EXTRA_NOTIF_ID, notifId)
        }
        // 每个日程的每个按钮都要有独立 requestCode，否则 extras 会被覆盖
        val requestCode = (notifId and 0x00FFFFFF) * 4 + priority
        val pending = PendingIntent.getBroadcast(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Action.Builder(
            R.drawable.ic_stat_schedule,
            label,
            pending
        ).build()
    }

    /** 与 Dart 侧 SchedulePriority 的 index 对齐：low=0 / medium=1 / high=2 */
    private object SchedulePriorityIndex {
        const val LOW = 0
        const val MEDIUM = 1
        const val HIGH = 2
    }
}
