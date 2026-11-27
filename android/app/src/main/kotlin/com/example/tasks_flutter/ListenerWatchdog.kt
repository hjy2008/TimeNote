package com.example.tasks_flutter

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * 通知监听守护：App 运行期间持续巡检通知监听服务。
 *
 * 只要进程活着（打开 App 后 / 系统绑定通知监听服务时），就按 [CHECK_MS] 周期检查：
 * 「通知使用权开着，但监听服务没连上」→ 立即 requestRebind，并持续重试 **直到连上为止**
 * （间隔 3s → 6s → 12s → 24s → 30s 封顶；连上后恢复常规巡检）。
 *
 * 用户不需要再手动去系统设置里把「通知使用权」关掉再打开。
 * 巡检只读一次系统设置 + 进程内静态标记，不轮询通知内容，开销极小。
 */
object ListenerWatchdog {
    private const val TAG = "MessageGuard"

    /// 正常巡检间隔（已连接 / 无权限时）
    private const val CHECK_MS = 15_000L

    /// 第一次巡检稍微等一下，让系统先把监听服务绑起来，避免误判后无意义重连
    private const val INITIAL_MS = 5_000L

    /// 断开后的重试间隔：从 3s 开始翻倍，30s 封顶，直到连上
    private const val RETRY_MIN_MS = 3_000L
    private const val RETRY_MAX_MS = 30_000L

    private val main = Handler(Looper.getMainLooper())

    private var appContext: Context? = null
    private var running = false
    private var delay = CHECK_MS
    private var disconnected = false

    private val tick = object : Runnable {
        override fun run() {
            val context = appContext ?: return

            // 权限没开：重连没有意义，恢复常规巡检（等用户去开启）
            if (!ListenerRebinder.hasNotificationAccess(context)) {
                if (disconnected) {
                    Log.i(TAG, "守护：通知使用权未开启，暂停重连")
                    disconnected = false
                }
                delay = CHECK_MS
                main.postDelayed(this, delay)
                return
            }

            // 已连上：恢复常规巡检
            if (ListenerRebinder.isConnected()) {
                if (disconnected) {
                    Log.i(TAG, "守护：通知监听已恢复")
                    disconnected = false
                }
                delay = CHECK_MS
                main.postDelayed(this, delay)
                return
            }

            // 已授权但没连上：请求重绑，并持续重试直到成功
            if (!disconnected) {
                disconnected = true
                delay = RETRY_MIN_MS
                Log.i(TAG, "守护：通知监听未连接，开始自动重连直到连上")
            }
            ListenerRebinder.requestRebind(context)
            main.postDelayed(this, delay)
            delay = (delay * 2).coerceAtMost(RETRY_MAX_MS)
        }
    }

    /**
     * 幂等启动：App 启动（MainActivity.onCreate）/ 通知监听服务创建时调用。
     * 进程活着期间会一直巡检；进程被系统回收后，下次运行会自动重启。
     */
    fun start(context: Context) {
        if (running) return
        running = true
        appContext = context.applicationContext
        delay = CHECK_MS
        Log.i(TAG, "通知监听守护已启动")
        main.removeCallbacks(tick)
        main.postDelayed(tick, INITIAL_MS)
    }
}
