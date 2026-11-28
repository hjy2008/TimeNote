package com.example.tasks_flutter

import android.content.Context
import android.util.Log

/**
 * 通知监听守护（v2.7.0 引入）。
 *
 * 2.14.2 起重连逻辑统一收敛到 [ListenerRepair] 状态机（requestRebind → 解绑重绑
 * → 组件开关逐级升级），这里只保留入口，避免 MainActivity / 监听服务两处调用点改动。
 *
 * 只要进程活着就每 15s 检查一次「授权还在、但监听没连上」，按状态机自动修复；
 * 进程被杀后由 `:keepalive` 常驻服务的 [ListenerRepairReceiver] 广播唤醒主进程继续。
 */
object ListenerWatchdog {
    private const val TAG = "MessageGuard"

    fun start(context: Context) {
        Log.i(TAG, "通知监听守护已启动（2.14.2 状态机）")
        ListenerRepair.start(context)
    }
}
