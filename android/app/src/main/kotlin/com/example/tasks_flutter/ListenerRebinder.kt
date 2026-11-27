package com.example.tasks_flutter

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.util.Log

/**
 * 通知监听服务的「自愈」。
 *
 * 现象：App 更新（覆盖安装）后，系统有时不会自动把 [ScheduleNotificationListener]
 * 重新绑上——通知使用权明明还开着，但时笺就是收不到通知；用户必须去系统设置里
 * 把「通知使用权」关掉再打开才恢复。
 *
 * 这里用系统公开 API [NotificationListenerService.requestRebind]（API 24+，
 * 官方文档明确它是「未连接时唯一可以安全调用」的方法）主动请求系统重绑：
 * 不改用户的授权状态、不需要用户手动开关。
 *
 * 触发点：
 * 1. [PackageReplacedReceiver]：App 更新完成（ACTION_MY_PACKAGE_REPLACED）；
 * 2. [MainActivity.onResume]：打开 App 时发现「已授权但没连上」。
 *
 * 若连续重试仍连不上（部分 ROM 限制 requestRebind），页面会显示「监听未连接」
 * 并提供「重新连接 / 去通知使用权页」的手动兜底；授权确实被系统清掉时，
 * 更新后会发一条通知引导用户重新开启（见 [postAccessLostReminder]）。
 */
object ListenerRebinder {
    private const val TAG = "MessageGuard"

    /// 本工程自己的状态记忆（和通知队列分开，避免互相覆盖）
    private const val PREF = "tasks_listener_state"
    private const val KEY_WAS_GRANTED = "was_granted"
    private const val KEY_LAST_REBIND = "last_rebind_at"

    /// 同一进程 30s 内最多主动重绑一次，避免 onResume 频繁调用
    private const val COOLDOWN_MS = 30_000L

    private const val REMINDER_ID = 9101
    private const val CHANNEL_ID = "message_guard"

    private val main = Handler(Looper.getMainLooper())

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREF, Context.MODE_PRIVATE)

    /** 用户是否还在系统设置里给时笺开着「通知使用权」 */
    fun hasNotificationAccess(context: Context): Boolean {
        val enabled = Settings.Secure.getString(
            context.contentResolver,
            "enabled_notification_listeners"
        ).orEmpty()
        if (enabled.isEmpty()) return false
        val own = ComponentName(context, ScheduleNotificationListener::class.java)
        return enabled.split(":").any {
            it == own.flattenToString() || it.startsWith("${context.packageName}/")
        }
    }

    /** 监听服务是否真的连上了（同一进程内的静态标记，更新回调见服务本体） */
    fun isConnected(): Boolean = ScheduleNotificationListener.connected

    /** 记录「用户授权过」，用于下次更新后判断是不是被系统清掉了 */
    fun markGranted(context: Context) {
        prefs(context).edit().putBoolean(KEY_WAS_GRANTED, true).apply()
    }

    fun wasGranted(context: Context): Boolean =
        prefs(context).getBoolean(KEY_WAS_GRANTED, false)

    /**
     * 2.6.0 及更早版本没有 `was_granted` 记录：用通知队列的 SharedPreferences 文件
     * 是否存在来推断「用户授权过、而且真的收到过通知」，供升级到本版本后的首次检查使用。
     */
    fun hadNotificationHistory(context: Context): Boolean = try {
        java.io.File(
            context.applicationContext.dataDir,
            "shared_prefs/tasks_notification_queue.xml"
        ).exists()
    } catch (_: Exception) {
        false
    }

    /**
     * 已授权但监听没连上时请求系统重绑。
     *
     * @param force true 时忽略冷却（用户手动点「重新连接」）
     * @return 本次是否真的发起了重绑（未授权 / 已连接 / 冷却中 返回 false）
     */
    fun healIfNeeded(context: Context, force: Boolean = false): Boolean {
        if (!hasNotificationAccess(context)) return false
        markGranted(context)
        if (isConnected()) return false
        val p = prefs(context)
        val now = System.currentTimeMillis()
        if (!force && now - p.getLong(KEY_LAST_REBIND, 0L) < COOLDOWN_MS) return false
        p.edit().putLong(KEY_LAST_REBIND, now).apply()
        rebindWithRetry(context)
        return true
    }

    /**
     * 立刻 requestRebind，之后每隔 [intervalMs] 再检查一次，共请求 [attempts] 次；
     * 一旦 [isConnected] 变 true 就提前结束并回调 [onDone]（在主线程序）。
     */
    fun rebindWithRetry(
        context: Context,
        attempts: Int = 3,
        intervalMs: Long = 1_800L,
        onDone: (() -> Unit)? = null
    ) {
        val app = context.applicationContext
        var remaining = attempts.coerceAtLeast(1)
        val task = object : Runnable {
            override fun run() {
                // 连上了 / 授权没了 → 不用再试
                if (isConnected() || !hasNotificationAccess(app)) {
                    onDone?.invoke()
                    return
                }
                if (remaining <= 0) {
                    onDone?.invoke()
                    return
                }
                remaining--
                requestRebind(app)
                main.postDelayed(this, intervalMs)
            }
        }
        main.post(task)
    }

    /** 单次请求系统重新绑定（不改变授权；未授权时系统会忽略） */
    fun requestRebind(context: Context): Boolean = try {
        NotificationListenerService.requestRebind(
            ComponentName(context, ScheduleNotificationListener::class.java)
        )
        Log.i(TAG, "requestRebind：已请求系统重新绑定通知监听")
        true
    } catch (e: Throwable) {
        Log.w(TAG, "requestRebind 失败：${e.message}")
        false
    }

    /**
     * 更新后发现「通知使用权被系统清掉」时提醒用户重新授权（能点进授权页）。
     * 和监听没连上是两回事：这种情况 App 无法代开，只能引导。
     */
    fun postAccessLostReminder(context: Context) {
        val app = context.applicationContext
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "消息保障提醒",
                        NotificationManager.IMPORTANCE_DEFAULT
                    ).apply {
                        description = "更新后通知使用权被系统关闭时提醒重新开启"
                    }
                )
            }
        }
        val launch = Intent(app, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(MainActivity.EXTRA_OPEN_NOTIFICATION_ACCESS, true)
        }
        val contentIntent = PendingIntent.getActivity(
            app,
            REMINDER_ID,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(app, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(app)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_schedule)
            .setContentTitle("时笺需要重新开启通知使用权")
            .setContentText("系统在更新后关闭了通知使用权，点这里去开启，避免漏掉日程。")
            .setStyle(
                Notification.BigTextStyle().bigText(
                    "系统在更新后关闭了通知使用权，点这里去开启，避免漏掉日程。\n\n" +
                        "路径：设置 → 通知与状态栏 → 通知使用权 → 时笺。"
                )
            )
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setCategory(Notification.CATEGORY_REMINDER)
        try {
            nm.notify(REMINDER_ID, builder.build())
        } catch (_: Exception) {
            // 通知权限被关时静默忽略
        }
    }
}
