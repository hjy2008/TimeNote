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
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {

    companion object {
        /// 点「更新后需要重新开启通知使用权」通知时带上的标记，进入 App 后直接跳授权页
        const val EXTRA_OPEN_NOTIFICATION_ACCESS = "open_notification_access"
    }

    private val eventChannelName = "tasks_flutter/notifications"
    private val methodChannelName = "tasks_flutter/notification_methods"

    /// 标签自定义图标：从系统相册选一张图，缩到 256px 以内存进 App 私有目录
    private val tagIconChannelName = "tasks_flutter/tag_icon_methods"
    private val requestPickTagIcon = 2101
    private var pendingTagIconResult: MethodChannel.Result? = null

    private val addedChannelId = "schedule_added_v2"
    private val extractFailedChannelId = "schedule_extract_failed_v2"

    /** 2.10.0 及更早用过的旧渠道（可能被 ROM 建成静音/低优先级且不可修改），升级后删除重建 */
    private val legacyChannelIds = listOf("schedule_added", "schedule_extract_failed")

    private var methodChannel: MethodChannel? = null
    private var appliedReceiver: BroadcastReceiver? = null

    /// 正在等用户作答的通知权限申请（回答后回给 Dart 真实结果）
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // App 运行期间持续巡检通知监听服务，未连接就自动重连直到成功
        ListenerWatchdog.start(applicationContext)
        // 前台常驻服务保活（用户可在「设置 → 消息保障 → 后台常驻」关闭）
        KeepAlive.sync(applicationContext, fromForeground = true)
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
        // 用户从系统里关掉通知使用权 / 改了「后台常驻」后回到前台：状态对齐一次
        KeepAlive.sync(this, fromForeground = true)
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

        // 通知按钮（改优先级 / 删除）把动作写进队列后发广播：App 在跑时让 Dart 立刻消费
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                methodChannel?.invokeMethod("onScheduleAction", null)
            }
        }
        appliedReceiver = receiver
        val filter = IntentFilter(ScheduleActionReceiver.ACTION_APPLIED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receiver, filter)
        }

        // 方法通道：通知权限、添加日程通知、标签按钮回调、授权页跳转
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
                    if (hasPostNotificationPermission() ||
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU
                    ) {
                        result.success(true)
                    } else if (pendingPermissionResult != null) {
                        // 已有一个授权请求在等用户操作
                        result.success(false)
                    } else {
                        // 等用户在系统弹窗里点完再回复，Dart 侧拿到的是真实结果
                        pendingPermissionResult = result
                        requestPostNotificationPermission()
                    }
                }
                "showScheduleAdded" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(args != null && showScheduleAdded(args))
                }
                "showExtractFailed" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(args != null && showExtractFailed(args))
                }
                "showTestNotification" -> result.success(showTestNotification())
                "consumePendingScheduleActions" ->
                    result.success(PendingScheduleActionStore.consume(this))
                else -> result.notImplemented()
            }
        }

        // 标签图标：设置页从相册选图 → 拷贝到 App 私有目录后返回路径给 Dart
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            tagIconChannelName
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickTagIcon" -> pickTagIcon(result)
                else -> result.notImplemented()
            }
        }

        // 消息保障：自启动 / 关联启动 / 后台白名单（独立 MethodChannel）
        MessageGuard.register(this, flutterEngine.dartExecutor.binaryMessenger)

        // 应用自动更新：安装权限查询 / 授权页 / APK 校验 / 拉起系统安装器
        ApkInstaller.register(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        // 通知权限刚授予：告诉 Dart，让它把刚才没发出去的那条通知补发一次
        if (requestCode == 1001) {
            val granted = hasPostNotificationPermission()
            // 设置页「申请通知权限」在等结果：先把真实结果回过去
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
            if (granted) {
                methodChannel?.invokeMethod("onNotificationPermissionGranted", null)
            }
        }
    }

    // ── 标签自定义图标 ──

    /** 打开系统相册选图；结果在 onActivityResult 里回给 Dart（路径 / null） */
    private fun pickTagIcon(result: MethodChannel.Result) {
        if (pendingTagIconResult != null) {
            result.success(null) // 已有一个选择框在等用户操作
            return
        }
        pendingTagIconResult = result
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            type = "image/*"
            addCategory(Intent.CATEGORY_OPENABLE)
        }
        try {
            startActivityForResult(
                Intent.createChooser(intent, "选择标签图标"), requestPickTagIcon
            )
        } catch (_: Exception) {
            pendingTagIconResult = null
            result.success(null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != requestPickTagIcon) return
        val result = pendingTagIconResult
        pendingTagIconResult = null
        if (result == null) return
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        result.success(
            try {
                saveTagIcon(uri)
            } catch (_: Exception) {
                null
            }
        )
    }

    /**
     * 把选中的图片缩到 256px 以内、转成 PNG 存进 files/tag_icons/，
     * 返回绝对路径给 Dart（Dart 侧用 Image.file 显示）。
     */
    private fun saveTagIcon(uri: Uri): String? {
        val dir = File(filesDir, "tag_icons").apply { mkdirs() }
        // 先只读尺寸，算采样率，避免把相册原图（几 MB）整张塞进 App 数据目录
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, bounds)
        }
        var sample = 1
        var maxSide = maxOf(bounds.outWidth, bounds.outHeight)
        while (maxSide / sample > 256) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        val bitmap = contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, opts)
        } ?: return null
        val file = File(dir, "tag_${System.currentTimeMillis()}.png")
        FileOutputStream(file).use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
        // 最多留 60 张，避免反复换图把 App 数据目录撑大
        dir.listFiles()?.sortedBy { it.lastModified() }?.dropLast(60)?.forEach { it.delete() }
        return file.absolutePath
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
        pendingPermissionResult = null
        pendingTagIconResult = null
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
        // 旧渠道一旦创建，声音/重要级别就改不了了（Android 渠道机制），升级后删掉换新渠道
        legacyChannelIds.forEach { id ->
            if (nm.getNotificationChannel(id) != null) nm.deleteNotificationChannel(id)
        }
        createChannel(
            nm, addedChannelId, "日程添加提醒", NotificationManager.IMPORTANCE_HIGH,
            "成功添加日程后提醒（带提示音与震动），可直接设置标签"
        )
        createChannel(
            nm, extractFailedChannelId, "日程提取失败提醒", NotificationManager.IMPORTANCE_DEFAULT,
            "判定为日程但大模型没提取成功时提醒，点按回到时笺查看或手动补录"
        )
    }

    /** 建渠道：显式写入默认提示音 + 震动 + 呼吸灯，避免部分 ROM 新渠道默认静默 */
    private fun createChannel(
        nm: NotificationManager,
        id: String,
        name: String,
        importance: Int,
        description: String
    ) {
        if (nm.getNotificationChannel(id) != null) return
        val channel = NotificationChannel(id, name, importance)
        channel.description = description
        channel.setSound(
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        channel.enableVibration(true)
        channel.vibrationPattern = longArrayOf(0, 220, 120, 220)
        channel.enableLights(true)
        channel.lightColor = 0xFF2F6BFF.toInt()
        nm.createNotificationChannel(channel)
    }

    /**
     * 标题固定为「成功添加日程」，正文列出该日程的标题 / 时间 / 地点，
     * 并带用户标签的快捷按钮（标签 id / 文案都由 Dart 侧按设置传入，最多 3 个）
     * +「删除」按钮。返回是否真的发出（无通知权限时返回 false，Dart 侧会去申请权限）。
     */
    private fun showScheduleAdded(args: Map<*, *>): Boolean {
        if (!hasPostNotificationPermission()) return false
        val id = args["id"] as? String ?: return false
        val title = args["title"] as? String ?: ""
        val time = args["time"] as? String ?: "时间待定"
        val location = args["location"] as? String ?: ""
        // 快捷按钮：Dart 侧按用户「设置 → 标签」的顺序传入 [{id, name}]，最多 3 个
        // （Android 通知最多显示 3 个按钮）；改名 / 增删 / 排序都会同步到这里。
        val tagButtons = (args["tagButtons"] as? List<*>)?.mapNotNull { raw ->
            val m = raw as? Map<*, *> ?: return@mapNotNull null
            val tagId = (m["id"] as? String).orEmpty()
            if (tagId.isEmpty()) return@mapNotNull null
            val label = (m["name"] as? String).orEmpty().ifBlank { "标签" }
            tagId to label
        }.orEmpty()
        // 兼容旧版 Dart（只传文案 tagLabels）：按默认三档顺序展示
        val fallbackLabels =
            (args["tagLabels"] as? List<*>)?.mapNotNull { it as? String }.orEmpty()
        val defaultTagIds = listOf("urgent", "medium", "normal")
        val defaultTagNames = listOf("紧急", "中等", "一般")
        val buttons = tagButtons.ifEmpty {
            defaultTagIds.mapIndexed { i, tagId ->
                tagId to (fallbackLabels.getOrNull(i)?.ifBlank { defaultTagNames[i] }
                    ?: defaultTagNames[i])
            }
        }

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
            .setLargeIcon(largeIcon())
            .setColor(0xFF2F6BFF.toInt())
            .setContentTitle("成功添加日程")
            .setContentText(collapsed)
            .setStyle(Notification.BigTextStyle().bigText(expanded))
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setCategory(Notification.CATEGORY_STATUS)
            .apply {
                // 最多 3 个标签快捷按钮（数量少于 3 个时只显示现有标签）
                buttons.take(3).forEachIndexed { index, (tagId, label) ->
                    addAction(tagAction(id, notifId, index, tagId, label))
                }
                // 最后一个按钮：识别错了就直接删掉（进回收站，可恢复）
                addAction(deleteAction(id, notifId))
            }

        return try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(notifId, builder.build())
            true
        } catch (_: SecurityException) {
            false
        }
    }

    /**
     * 「日程提取失败」提醒：判定为日程但大模型没提取出结构化信息时发通知，
     * 让用户知道有漏，点通知回到 App 看日志或手动补录。
     * 返回是否真的发出（无通知权限时返回 false，Dart 侧会去申请权限）。
     */
    private fun showExtractFailed(args: Map<*, *>): Boolean {
        if (!hasPostNotificationPermission()) return false
        val source = (args["source"] as? String).orEmpty().ifBlank { "未知应用" }
        val title = (args["title"] as? String).orEmpty().ifBlank { "一条通知" }
        val reason = (args["reason"] as? String).orEmpty()
            .ifBlank { "渠道未配置或请求失败" }

        val collapsed = "$source：$title"
        val expanded = buildString {
            append("来源：").append(source)
            append("\n内容：").append(title)
            append("\n原因：").append(reason)
            append("\n\n可打开时笺查看「日志」，或把这条内容手动粘贴到 App 里重新分析。")
        }

        val notifId = "extract_failed_$source$title".hashCode()
        val contentIntent = PendingIntent.getActivity(
            this,
            notifId,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, extractFailedChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setLargeIcon(largeIcon())
            .setColor(0xFF2F6BFF.toInt())
            .setContentTitle("日程提取失败")
            .setContentText(collapsed)
            .setStyle(Notification.BigTextStyle().bigText(expanded))
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setCategory(Notification.CATEGORY_ERROR)

        return try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(notifId, builder.build())
            true
        } catch (_: SecurityException) {
            false
        }
    }

    /** 设置页「发送测试通知」：用真实渠道发一条测试，核对图标 / 提示音 / 权限是否正常 */
    private fun showTestNotification(): Boolean {
        if (!hasPostNotificationPermission()) return false
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, addedChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setLargeIcon(largeIcon())
            .setColor(0xFF2F6BFF.toInt())
            .setContentTitle("时笺通知测试")
            .setContentText("能看到新图标、听到提示音就说明通知正常")
            .setStyle(
                Notification.BigTextStyle().bigText(
                    "左边显示蓝紫渐变 + 白色便签 + 表盘的彩色图标 = 图标正常；\n" +
                        "同时听到提示音 / 震动 = 通知渠道正常。\n\n" +
                        "没有声音时：先确认手机没在静音/勿扰模式，再到「系统设置 → 通知 → 时笺 → 日程添加提醒」检查声音开关。"
                )
            )
            .setContentIntent(
                PendingIntent.getActivity(
                    this,
                    9001,
                    Intent(this, MainActivity::class.java).addFlags(
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    ),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
            .setAutoCancel(true)
            .setShowWhen(true)
            .setCategory(Notification.CATEGORY_STATUS)
        return try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(9001, builder.build())
            true
        } catch (_: SecurityException) {
            false
        }
    }

    /**
     * 通知大图标：从应用信息里取当前版本的彩色图标再画成 Bitmap。
     * 直接用 BitmapFactory.decodeResource(R.mipmap.ic_launcher) 在 Android 8+ 会拿到
     * 自适应图标的 XML、解不出位图（表现为通知里还是旧图标/没图标），所以走 Drawable 绘制。
     */
    private fun largeIcon(): Bitmap? {
        return try {
            val drawable = applicationInfo.loadIcon(packageManager)
            val size = 192
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, size, size)
            drawable.draw(canvas)
            bitmap
        } catch (_: Exception) {
            null
        }
    }

    /**
     * 通知上的标签快捷按钮：点按后把该日程改成 [tagId]（id 由 Dart 侧按用户
     * 标签传入，改名 / 自定义标签 / 排序都不用改原生代码）。
     */
    private fun tagAction(
        scheduleId: String,
        notifId: Int,
        index: Int,
        tagId: String,
        label: String
    ): Notification.Action {
        val intent = Intent(this, ScheduleActionReceiver::class.java).apply {
            action = ScheduleActionReceiver.ACTION_SET_PRIORITY
            putExtra(ScheduleActionReceiver.EXTRA_ID, scheduleId)
            putExtra(ScheduleActionReceiver.EXTRA_TAG_ID, tagId)
            putExtra(ScheduleActionReceiver.EXTRA_NOTIF_ID, notifId)
        }
        // 每个日程的每个按钮都要有独立 requestCode，否则 extras 会被覆盖
        val requestCode = (notifId and 0x00FFFFFF) * 4 + index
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

    /**
     * 通知上的「删除」按钮：错识别 / 不想留的日程一点就移进回收站（可恢复），
     * 和 App 内的删除是同一个语义；不拉起 App，不弹确认。
     */
    private fun deleteAction(scheduleId: String, notifId: Int): Notification.Action {
        val intent = Intent(this, ScheduleActionReceiver::class.java).apply {
            action = ScheduleActionReceiver.ACTION_DELETE
            putExtra(ScheduleActionReceiver.EXTRA_ID, scheduleId)
            putExtra(ScheduleActionReceiver.EXTRA_NOTIF_ID, notifId)
        }
        // 三个优先级按钮占 requestCode 的 +0/+1/+2，删除用 +3
        val requestCode = (notifId and 0x00FFFFFF) * 4 + 3
        val pending = PendingIntent.getBroadcast(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Action.Builder(
            R.drawable.ic_action_delete,
            "删除",
            pending
        ).build()
    }

}
