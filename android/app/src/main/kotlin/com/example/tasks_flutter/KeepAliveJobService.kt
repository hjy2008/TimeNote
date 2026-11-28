package com.example.tasks_flutter

import android.app.job.JobParameters
import android.app.job.JobService
import android.util.Log

/**
 * 保活周期任务（JobScheduler，运行在 `:keepalive` 进程）。
 *
 * 和 [KeepAliveAlarmReceiver] 的 15 分钟闹钟互为备份，作用是「换个系统入口」：
 * 部分 ROM 会限制 AlarmManager 的重复闹钟，但 JobScheduler 的持久任务
 * （[KeepAlive.scheduleJob] 里 setPersisted(true)）重启手机后由系统自动恢复，
 * 比开机广播更不容易被国产 ROM 的自启动策略拦掉。
 *
 * 任务触发后只做一次 [KeepAlive.ensureAlive]：对齐开关、按需重绑通知监听、
 * 尽量把常驻服务拉回来；periodic 任务会被系统自动再次调度。
 */
class KeepAliveJobService : JobService() {

    override fun onStartJob(params: JobParameters?): Boolean {
        Log.i("MessageGuard", "保活任务：JobScheduler 周期巡检")
        KeepAlive.ensureAlive(applicationContext)
        // 同步完成，直接告诉系统本次任务结束
        return false
    }

    override fun onStopJob(params: JobParameters?): Boolean = true
}
