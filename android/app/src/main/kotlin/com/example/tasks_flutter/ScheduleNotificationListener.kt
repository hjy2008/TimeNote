package com.example.tasks_flutter

import android.app.Notification
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * 系统级通知监听服务：被动接收所有通知，抽取标题/正文/来源 App 后推给 Flutter。
 *
 * 低功耗关键：NotificationListenerService 是事件驱动的，只有通知到达时才回调，
 * 不轮询、不常驻唤醒 CPU。
 *
 * 可靠性关键：Flutter 侧的 EventChannel 只有在 MainActivity 运行时才挂上，
 * 之前 UI 不在前台时收到通知会被直接丢掉（用户表现为「收不到通知消息」）。
 * 现在所有通知都会先落到 SharedPreferences 队列（最多 200 条），
 * Flutter 侧挂载时由 [drain] 一次性补发，之后实时推送。
 */
class ScheduleNotificationListener : NotificationListenerService() {

    companion object {
        private const val PREF = "tasks_notification_queue"
        private const val KEY = "pending"
        private const val MAX = 200

        @Volatile
        var eventSink: EventChannel.EventSink? = null

        /**
         * 系统是否真的把监听服务连上了。
         *
         * App 更新 / 进程被回收后，授权可能还在但系统没重绑——[ListenerRebinder]
         * 靠这个标记判断要不要 requestRebind，页面也用它显示「监听已连接 / 未连接」。
         */
        @Volatile
        var connected: Boolean = false
            private set

        private val main = Handler(Looper.getMainLooper())

        /// 监听连接期间周期性写「心跳文件」，供 :keepalive 独立进程判断监听是否掉线
        private val heartbeatHandler = Handler(Looper.getMainLooper())
        private var heartbeatTask: Runnable? = null

        /// 连上后启动心跳（每 15s 一次）；进程被杀 / 解绑后心跳自然停更
        private fun startHeartbeat(context: Context) {
            stopHeartbeat()
            val app = context.applicationContext
            val task = object : Runnable {
                override fun run() {
                    KeepAlive.writeListenerHeartbeat(app)
                    heartbeatHandler.postDelayed(this, KeepAlive.LISTENER_HEARTBEAT_MS)
                }
            }
            heartbeatTask = task
            heartbeatHandler.post(task)
        }

        private fun stopHeartbeat() {
            heartbeatTask?.let { heartbeatHandler.removeCallbacks(it) }
            heartbeatTask = null
        }

        /// Flutter 侧挂上 / 摘掉 EventChannel；挂上时先补发积压通知
        fun attach(sink: EventChannel.EventSink?, context: Context) {
            eventSink = sink
            if (sink != null) drain(context)
        }

        /// 把积压的通知逐条推给 Flutter，然后清空队列
        fun drain(context: Context) {
            val sink = eventSink ?: return
            val prefs = context.getSharedPreferences(PREF, Context.MODE_PRIVATE)
            val json = prefs.getString(KEY, "[]") ?: "[]"
            if (json == "[]") return
            val arr = JSONArray(json)
            prefs.edit().remove(KEY).apply()
            main.post {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    sink.success(
                        hashMapOf<String, Any>(
                            "id" to o.optString("id"),
                            "packageName" to o.optString("packageName"),
                            "appName" to o.optString("appName"),
                            "title" to o.optString("title"),
                            "text" to o.optString("text"),
                            "timestamp" to o.optLong("timestamp"),
                        )
                    )
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        // 画面没打开、但系统把监听服务绑起来时也启动守护（进程活着就一直巡检）
        ListenerWatchdog.start(this)
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        connected = true
        // 记下来「用户授权过」，App 更新后若授权被系统清掉可据此提醒
        ListenerRebinder.markGranted(this)
        // 写心跳：:keepalive 进程的常驻服务靠它判断「主进程还活着、监听正常」
        KeepAlive.writeListenerHeartbeat(this)
        startHeartbeat(this)
        // 取消断开后的退避重试
        KeepAlive.onListenerConnected()
        // 监听已经连上：把常驻服务也对齐上（后台启动可能被系统拒绝，失败静默）
        KeepAlive.sync(this, fromForeground = false)
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        connected = false
        stopHeartbeat()
        KeepAlive.clearListenerHeartbeat(this)
        // 授权还在但系统断开了监听：立刻 requestRebind，并按 1s→8s 退避重试直到连上。
        // 进程若还活着，这一层最有效；进程被杀的情况交给 :keepalive 常驻服务的
        // 心跳巡检（1 分钟内）和 15 分钟巡检闹钟。
        KeepAlive.onListenerDisconnected(this)
    }

    override fun onDestroy() {
        connected = false
        stopHeartbeat()
        KeepAlive.clearListenerHeartbeat(this)
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val n = sbn.notification ?: return
        // 自己 / 常驻前台通知 / 分组摘要：都不是日程来源
        if (sbn.packageName == packageName) return
        if (n.flags and Notification.FLAG_ONGOING_EVENT != 0) return
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return

        val extras = n.extras ?: return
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
        // 先落盘，再尝试实时推送；Flutter 未挂载时由 drain() 补发
        savePending(map)
        if (eventSink != null) drain(this)
    }

    private fun savePending(map: HashMap<String, Any>) {
        try {
            val prefs = getSharedPreferences(PREF, Context.MODE_PRIVATE)
            val arr = JSONArray(prefs.getString(KEY, "[]") ?: "[]")
            val o = JSONObject()
            for ((k, v) in map) o.put(k, v)
            arr.put(o)
            while (arr.length() > MAX) arr.remove(0)
            prefs.edit().putString(KEY, arr.toString()).apply()
        } catch (_: Exception) {
            // 队列失败不影响实时路径
        }
    }

    private fun appLabel(pkg: String): String = try {
        val pm = packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    } catch (e: Exception) {
        pkg
    }
}
