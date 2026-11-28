package com.example.tasks_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 保活巡检广播（运行在 `:keepalive` 进程）。两个动作：
 *
 * - [ACTION_TICK]：15 分钟一次的周期巡检（含重启 / 更新后补排的那次）；
 * - [ACTION_REVIVE]：常驻服务刚被系统或 ROM 杀掉时排的单次「快速复活」，
 *   15 秒后触发（[KeepAlive.scheduleQuickRevive]），尽量让常驻通知早点回来。
 *
 * 场景：App 彻底没在运行（进程被 ROM 清理 / 用户很久没打开）。系统不会主动
 * 重连已经断掉的监听服务，所以只能靠自己排的广播把 `:keepalive` 进程叫起来：
 * 1. 检查授权还在、监听心跳过期 → requestRebind（系统会重新拉起主进程并绑定监听）；
 * 2. 常驻服务被清掉了 → 尝试重新拉起（Android 12+ 后台启动可能被拒，
 *    开了「后台白名单」后系统允许后台拉起前台服务，成功率更高）；
 * 3. 用户关掉了「后台常驻」→ 撤销闹钟 / 任务，不再打扰。
 *
 * 用 InexactRepeating（非精确、可被系统批量对齐）+ WAKEUP，耗电可忽略。
 */
class KeepAliveAlarmReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_TICK = "com.example.tasks_flutter.KEEP_ALIVE_TICK"
        const val ACTION_REVIVE = "com.example.tasks_flutter.KEEP_ALIVE_REVIVE"
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_TICK, ACTION_REVIVE -> {
                Log.i("MessageGuard", "保活巡检：${intent.action}")
                KeepAlive.ensureAlive(context.applicationContext)
            }
        }
    }
}
