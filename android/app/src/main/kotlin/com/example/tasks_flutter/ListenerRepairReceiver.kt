package com.example.tasks_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 主进程修复入口（2.14.2，默认运行在主进程）。
 *
 * 为什么需要它：[KeepAliveService] 跑在 `:keepalive` 独立进程，它只会读「监听心跳」
 * 文件，**无法在 :keepalive 里做更复杂的修复**（组件开关、解绑重绑都要在主进程做，
 * 也看不到主进程的 `connected` 状态）。以前它只会盲目调用 `requestRebind`——系统
 * 一旦不响应，就永远连不上。
 *
 * 现在 :keepalive 发现监听心跳过期时，发一条**显式广播**把主进程叫起来：
 * 显式广播不受 Android 8+ 后台广播限制，能拉起主进程；主进程收到后跑完整的
 * [ListenerRepair] 状态机（requestRebind → 解绑重绑 → 组件开关升级）。
 * 这样即使主进程早就被 ROM 杀掉，重连也会自动往上升级，不需要用户手动点。
 */
class ListenerRepairReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_REPAIR = "com.example.tasks_flutter.action.REPAIR_LISTENER"
    }

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != ACTION_REPAIR) return
        Log.i("MessageGuard", "收到 :keepalive 唤醒：开始修复通知监听")
        ListenerRepair.request(
            context.applicationContext,
            force = true,
            reason = "keepalive"
        )
    }
}
