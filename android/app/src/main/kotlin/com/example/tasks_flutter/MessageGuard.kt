package com.example.tasks_flutter

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * 「消息保障」原生桥：查询 / 打开决定 App 能否长期接收通知的系统开关。
 *
 * 四件套 + 后台常驻：
 * 1. 通知使用权（NotificationListenerService 系统授权）——可直接查询；
 * 2. 后台白名单（忽略电池优化）——可直接查询，也能直接弹系统确认框；
 * 3. 自启动 / 4. 关联启动——各厂商只在「安全中心 / 手机管家」里给开关，
 *    Android 没有查询接口，只能按厂商尝试打开对应页面，是否已开启由用户确认。
 *
 * 「后台常驻」是 App 自己的前台服务开关（[KeepAlive]），可直接读写，不需要跳系统页。
 *
 * 所有跳转都 try/catch：目标页面不存在时回退「应用详情」页，不向 Dart 抛异常。
 * 新增厂商只需在 [autoStartCandidates] 里加一行 ComponentName。
 */
object MessageGuard {
    const val CHANNEL = "tasks_flutter/message_guard"

    fun register(activity: Activity, messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getState" -> result.success(state(activity))
                "openNotificationAccessSettings" ->
                    result.success(start(activity, Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)))
                // 2.14.2：不再只是 requestRebind，而是触发完整修复状态机
                // （requestRebind → 解绑重绑 → 组件开关逐级升级）
                "rebindListener" -> result.success(ListenerRepair.repairNow(activity))
                // 监听诊断文本（用户可复制反馈；不含通知内容）
                "listenerDiagnostics" -> result.success(ListenerRepair.diagnostics(activity))
                "requestBatteryWhitelist" ->
                    result.success(requestBatteryWhitelist(activity))
                "setKeepAliveEnabled" -> {
                    // 前台常驻服务开关（活动页里调用，允许拉起前台服务）
                    val enabled = call.arguments as? Boolean ?: true
                    KeepAlive.setEnabled(activity, enabled)
                    result.success(KeepAlive.isEnabled(activity))
                }
                "openAutoStartSettings" -> result.success(openAutoStart(activity))
                // 关联启动在大多数 ROM 与自启动同页（MIUI 自启动管理、ColorOS 启动管理），
                // 复用同一组候选页面即可；页面文案由 Dart 侧区分。
                "openAssociateStartSettings" -> result.success(openAutoStart(activity))
                "openAppDetailsSettings" ->
                    result.success(start(activity, appDetails(activity)))
                else -> result.notImplemented()
            }
        }
    }

    // ── 状态查询 ──

    private fun state(context: Context): Map<String, Any> = hashMapOf(
        "notificationAccess" to hasNotificationAccess(context),
        // 授权开着但监听没连上（App 更新后常见）：页面据此显示「未连接 / 重新连接」
        "listenerConnected" to ListenerRebinder.isConnected(),
        // 2.14.2 自动重连状态机：connected / rebinding / needsUser / idle
        "listenerState" to ListenerRepair.state(context),
        "listenerHealAttempts" to ListenerRepair.attempts(context),
        "batteryWhitelisted" to isIgnoringBatteryOptimizations(context),
        // 后台常驻（前台服务保活，运行在 :keepalive 独立进程）：是否开启 / 当前是否在跑
        "keepAliveEnabled" to KeepAlive.isEnabled(context),
        "keepAliveRunning" to KeepAlive.isRunning(context),
        "manufacturer" to Build.MANUFACTURER.orEmpty(),
        "brand" to Build.BRAND.orEmpty(),
        "sdkInt" to Build.VERSION.SDK_INT,
    )

    private fun hasNotificationAccess(context: Context): Boolean {
        val access = ListenerRebinder.hasNotificationAccess(context)
        // 顺手记录「用户授权过」，供下次更新后判断授权是否被系统清掉
        if (access) ListenerRebinder.markGranted(context)
        return access
    }

    private fun isIgnoringBatteryOptimizations(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            ?: return false
        return pm.isIgnoringBatteryOptimizations(context.packageName)
    }

    // ── 跳转系统设置 ──

    /** 直接弹「忽略电池优化」确认框；已被系统/ROM 限制时逐级回退。 */
    private fun requestBatteryWhitelist(activity: Activity): Boolean {
        if (isIgnoringBatteryOptimizations(activity)) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val direct = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                .setData(Uri.parse("package:${activity.packageName}"))
            if (start(activity, direct)) return true
        }
        // 有的 ROM 屏蔽上面的系统弹窗：先试 MIUI 省电策略页，再退到白名单列表页
        if (isXiaomi() && openXiaomiPowerKeeper(activity)) return true
        if (start(activity, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))) {
            return true
        }
        return start(activity, appDetails(activity))
    }

    private fun openXiaomiPowerKeeper(activity: Activity): Boolean {
        val label = try {
            val pm = activity.packageManager
            pm.getApplicationLabel(pm.getApplicationInfo(activity.packageName, 0)).toString()
        } catch (_: Exception) {
            activity.packageName
        }
        val intent = Intent()
            .setComponent(
                ComponentName(
                    "com.miui.powerkeeper",
                    "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"
                )
            )
            .putExtra("package_name", activity.packageName)
            .putExtra("package_label", label)
        return start(activity, intent)
    }

    private fun openAutoStart(activity: Activity): Boolean {
        for (intent in autoStartCandidates()) {
            if (start(activity, intent)) return true
        }
        // 找不到厂商页面：退到应用详情，用户可继续进「权限 / 电池」页
        return start(activity, appDetails(activity))
    }

    private fun autoStartCandidates(): List<Intent> {
        val m = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase(Locale.ROOT)
        val out = mutableListOf<Intent>()
        fun add(pkg: String, cls: String) {
            out.add(Intent().setComponent(ComponentName(pkg, cls)))
        }
        when {
            m.contains("xiaomi") || m.contains("redmi") || m.contains("poco") -> {
                add(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity"
                )
                add(
                    "com.miui.securitycenter",
                    "com.miui.powercenter.autostart.AutoStartManagementActivity"
                )
            }
            m.contains("huawei") || m.contains("honor") -> {
                add(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
                )
                add(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity"
                )
                add(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.optimize.process.ProtectActivity"
                )
            }
            m.contains("oppo") || m.contains("realme") || m.contains("oneplus") -> {
                add(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.permission.startup.StartupAppListActivity"
                )
                add(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.startupapp.StartupAppListActivity"
                )
                add(
                    "com.oppo.safe",
                    "com.oppo.safe.permission.startup.StartupAppListActivity"
                )
            }
            m.contains("vivo") || m.contains("iqoo") -> {
                add(
                    "com.vivo.permissionmanager",
                    "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"
                )
                add(
                    "com.iqoo.secure",
                    "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"
                )
            }
            m.contains("meizu") -> {
                add("com.meizu.safe", "com.meizu.safe.permission.SmartBGActivity")
                add("com.meizu.safe", "com.meizu.safe.security.SmartBGActivity")
            }
            m.contains("samsung") -> {
                add(
                    "com.samsung.android.lool",
                    "com.samsung.android.sm.ui.battery.BatteryActivity"
                )
                add(
                    "com.samsung.android.sm",
                    "com.samsung.android.sm.ui.battery.BatteryActivity"
                )
            }
            m.contains("asus") -> {
                add(
                    "com.asus.mobilemanager",
                    "com.asus.mobilemanager.autostart.AutoStartManagementActivity"
                )
                add("com.asus.mobilemanager", "com.asus.mobilemanager.MainActivity")
            }
            m.contains("letv") ->
                add("com.letv.android.letvsafe", "com.letv.android.letvsafe.AutobootManageActivity")
            m.contains("nokia") ->
                add(
                    "com.evenwell.powersaving.g3",
                    "com.evenwell.powersaving.g3.exceptionopt.ui.ExceptionListActivity"
                )
            m.contains("transsion") || m.contains("tecno") ||
                m.contains("infinix") || m.contains("itel") -> {
                add(
                    "com.transsion.phonemaster",
                    "com.transsion.phonemaster.permission.autostart.AutoStartActivity"
                )
                add(
                    "com.transsion.phonemaster",
                    "com.transsion.phonemaster.activity.autostart.AutoStartActivity"
                )
            }
        }
        return out
    }

    private fun isXiaomi(): Boolean {
        val m = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase(Locale.ROOT)
        return m.contains("xiaomi") || m.contains("redmi") || m.contains("poco")
    }

    private fun appDetails(context: Context): Intent =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .setData(Uri.parse("package:${context.packageName}"))

    private fun start(activity: Activity, intent: Intent): Boolean = try {
        activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: Exception) {
        false
    }
}
