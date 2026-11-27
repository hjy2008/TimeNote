import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 下载好的安装包信息（解析 + 签名校验结果，由原生侧返回）
class ApkInfo {
  /// 安装包内的包名
  final String packageName;
  /// 安装包内的版本名
  final String versionName;
  /// 安装包内的版本号
  final int versionCode;
  /// 签名证书 SHA-256（大写，冒号分隔）
  final String certSha256;
  /// 是否与当前已安装应用的签名一致（防止镜像劫持替换）
  final bool sameSignature;

  const ApkInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.certSha256,
    required this.sameSignature,
  });

  static ApkInfo? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final m = raw.cast<Object?, Object?>();
    return ApkInfo(
      packageName: (m['packageName'] as String?) ?? '',
      versionName: (m['versionName'] as String?) ?? '',
      versionCode: (m['versionCode'] as num?)?.toInt() ?? 0,
      certSha256: (m['certSha256'] as String?) ?? '',
      sameSignature: m['sameSignature'] == true,
    );
  }
}

/// 安装流程结果
enum InstallOutcome {
  /// 已拉起系统安装界面
  started,
  /// 需要先授予「安装未知应用」权限
  permissionRequired,
  /// 失败（文件缺失 / 原生侧异常）
  failed,
}

/// 原生安装能力的桥：安装权限查询 / 去授权 / 拉起安装器 / APK 校验 / 打开网页
///
/// 原生侧实现见 android/app/src/main/kotlin/.../ApkInstaller.kt。
class ApkInstaller {
  static const MethodChannel _channel =
      MethodChannel('tasks_flutter/apk_installer');

  /// 当前是否已允许安装未知来源应用（Android 8+ 的「安装未知应用」开关）
  static Future<bool> canRequestPackageInstalls() async {
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
    } catch (e) {
      debugPrint('ApkInstaller.canRequestPackageInstalls failed: $e');
      return false;
    }
  }

  /// 打开系统设置里的「安装未知应用」授权页（授权后返回 App 自动继续装）
  static Future<bool> openInstallPermissionSettings() async {
    try {
      return await _channel
              .invokeMethod<bool>('openInstallPermissionSettings') ??
          false;
    } catch (e) {
      debugPrint('ApkInstaller.openInstallPermissionSettings failed: $e');
      return false;
    }
  }

  /// 解析安装包信息并与本应用签名对比（真机才有原生侧）
  static Future<ApkInfo?> inspectApk(String path) async {
    try {
      final raw =
          await _channel.invokeMethod<Object>('inspectApk', {'path': path});
      return ApkInfo.fromMap(raw);
    } catch (e) {
      debugPrint('ApkInstaller.inspectApk failed: $e');
      return null;
    }
  }

  /// 拉起系统安装器（需要已授予安装权限）
  static Future<InstallOutcome> installApk(String path) async {
    try {
      final ok = await _channel
              .invokeMethod<bool>('installApk', {'path': path}) ??
          false;
      return ok ? InstallOutcome.started : InstallOutcome.failed;
    } catch (e) {
      debugPrint('ApkInstaller.installApk failed: $e');
      return InstallOutcome.failed;
    }
  }

  /// 在浏览器打开链接（下载失败时引导用户手动去 GitHub 发布页）
  /// 打开邮件 App「写邮件」界面（收件人 / 标题已填好）；返回是否成功拉起
  static Future<bool> sendEmail({
    required String to,
    String subject = '',
  }) async {
    try {
      return await _channel.invokeMethod<bool>(
            'sendEmail',
            {'to': to, 'subject': subject},
          ) ??
          false;
    } catch (e) {
      debugPrint('ApkInstaller.sendEmail failed: $e');
      return false;
    }
  }

  static Future<bool> openUrl(String url) async {
    try {
      return await _channel.invokeMethod<bool>('openUrl', {'url': url}) ??
          false;
    } catch (e) {
      debugPrint('ApkInstaller.openUrl failed: $e');
      return false;
    }
  }
}
