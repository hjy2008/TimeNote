package com.example.tasks_flutter

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

/**
 * 应用自动更新用的原生能力：
 *  - canRequestPackageInstalls：是否已允许「安装未知应用」
 *  - openInstallPermissionSettings：跳到系统授权页，返回后 Dart 侧自动继续装
 *  - inspectApk：解析下载的 APK（包名/版本/签名），签名与当前应用不一致直接拦截
 *  - installApk：经 FileProvider 拉起系统安装器
 *  - openUrl：下载失败时打开 GitHub 发布页
 */
object ApkInstaller {
    private const val CHANNEL = "tasks_flutter/apk_installer"

    /** 与 AndroidManifest.xml 里 FileProvider 的 authorities 后缀保持一致 */
    private const val AUTHORITY_SUFFIX = ".fileprovider"

    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> result.success(canInstall(activity))
                "openInstallPermissionSettings" ->
                    result.success(openPermissionSettings(activity))
                "inspectApk" -> {
                    val path = call.argument<String>("path")
                    result.success(if (path.isNullOrEmpty()) null else inspect(activity, path))
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    result.success(!path.isNullOrEmpty() && install(activity, path))
                }
                "openUrl" -> {
                    val url = call.argument<String>("url")
                    result.success(!url.isNullOrEmpty() && openUrl(activity, url))
                }
                "sendEmail" -> {
                    val to = call.argument<String>("to").orEmpty()
                    val subject = call.argument<String>("subject").orEmpty()
                    result.success(sendEmail(activity, to, subject))
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Android 8.0（API 26）起才有「安装未知应用」开关，更早的系统直接可装 */
    private fun canInstall(activity: Activity): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return activity.packageManager.canRequestPackageInstalls()
    }

    private fun openPermissionSettings(activity: Activity): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            activity.startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        } catch (_: Exception) {
            // 个别 ROM 没有单应用授权页，退回到「应用管理」列表
            try {
                activity.startActivity(
                    Intent(Settings.ACTION_MANAGE_APPLICATIONS_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun inspect(activity: Activity, path: String): Map<String, Any?>? {
        val file = File(path)
        if (!file.isFile) return null
        val pm = activity.packageManager
        val info = packageInfo(pm, path, archive = true) ?: return null
        val own = packageInfo(pm, activity.packageName, archive = false)
        val apkSig = signerBytes(info)
        val ownSig = signerBytes(own)
        val sameSignature = apkSig != null && ownSig != null && apkSig.contentEquals(ownSig)
        return mapOf(
            "packageName" to (info.packageName ?: ""),
            "versionName" to (info.versionName ?: ""),
            "versionCode" to info.versionCode,
            "certSha256" to (apkSig?.let { sha256ColonHex(it) } ?: ""),
            "sameSignature" to sameSignature
        )
    }

    /**
     * 读取 PackageInfo：Android 9+ 用 GET_SIGNING_CERTIFICATES（兼容 v2/v3 签名），
     * 更早系统退回 GET_SIGNATURES；API 33+ 用 PackageInfoFlags。
     */
    @Suppress("DEPRECATION")
    private fun packageInfo(pm: PackageManager, target: String, archive: Boolean): PackageInfo? {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val f = PackageManager.PackageInfoFlags.of(flags.toLong())
            if (archive) pm.getPackageArchiveInfo(target, f)
            else pm.getPackageInfo(target, f)
        } else {
            if (archive) pm.getPackageArchiveInfo(target, flags)
            else pm.getPackageInfo(target, flags)
        }
    }

    /** 取首个签名证书字节：优先 signingInfo（API 28+），退回旧 signatures 字段 */
    @Suppress("DEPRECATION")
    private fun signerBytes(info: PackageInfo?): ByteArray? {
        if (info == null) return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners?.firstOrNull()?.let {
                return it.toByteArray()
            }
        }
        return info.signatures?.firstOrNull()?.toByteArray()
    }

    private fun install(activity: Activity, path: String): Boolean {
        if (!canInstall(activity)) return false
        val file = File(path)
        if (!file.isFile) return false
        return try {
            val uri = FileProvider.getUriForFile(
                activity,
                activity.packageName + AUTHORITY_SUFFIX,
                file
            )
            activity.startActivity(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_ACTIVITY_NEW_TASK
                    )
                }
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openUrl(activity: Activity, url: String): Boolean = try {
        activity.startActivity(
            Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        true
    } catch (_: Exception) {
        false
    }

    /**
     * 打开邮件 App 的「写邮件」界面（收件人 / 标题已填好）。
     * 优先 ACTION_SENDTO mailto:（邮件客户端的标准意图）；
     * 没有应用注册邮件协议时回退 ACTION_VIEW。
     */
    private fun sendEmail(activity: Activity, to: String, subject: String): Boolean {
        if (to.isBlank()) return false
        // 不能用 Uri.Builder().scheme("mailto").path(to)：path() 会给收件人前面
        // 补一个斜杠（mailto:/a@b），邮件 App 里收件人就成了“/a@b”。
        // 这里直接拼 mailto:，主题单独做 URL 编码。
        val recipient = to.trim()
        val encodedSubject = Uri.encode(subject)
        val uri = Uri.parse(
            if (encodedSubject.isEmpty()) {
                "mailto:$recipient"
            } else {
                "mailto:$recipient?subject=$encodedSubject"
            }
        )
        return try {
            activity.startActivity(
                Intent(Intent.ACTION_SENDTO, uri)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        } catch (_: Exception) {
            try {
                activity.startActivity(
                    Intent(Intent.ACTION_VIEW, uri)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun sha256ColonHex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        return digest.joinToString(":") { String.format("%02X", it) }
    }
}
