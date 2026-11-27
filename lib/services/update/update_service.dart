import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/constants.dart';
import 'apk_installer.dart';

/// 更新流程阶段
enum UpdatePhase {
  /// 还没检查过
  idle,

  /// 正在请求 GitHub Release
  checking,

  /// 已是最新版本
  upToDate,

  /// 发现新版本
  available,

  /// 正在下载安装包
  downloading,

  /// 下载完成且校验通过，等待安装
  downloaded,

  /// 检查或下载失败
  failed,
}

/// 解析后的 GitHub Release 信息
class AppRelease {
  /// 去掉 v 前缀的版本号，如 2.10.0
  final String version;

  /// 原始 tag，如 v2.10.0
  final String tagName;

  /// Release 正文（Markdown 更新说明）
  final String notes;

  /// Release 页面地址
  final Uri pageUrl;

  /// 安装包文件名
  final String apkFileName;

  /// GitHub 原始下载地址
  final Uri directApkUrl;

  /// 经 gh-proxy 镜像的下载地址（优先使用）
  final Uri apkUrl;

  /// 安装包大小（字节，0 = 未知）
  final int apkSize;

  final DateTime? publishedAt;

  const AppRelease({
    required this.version,
    required this.tagName,
    required this.notes,
    required this.pageUrl,
    required this.apkFileName,
    required this.directApkUrl,
    required this.apkUrl,
    required this.apkSize,
    this.publishedAt,
  });

  /// 人类可读的体积，如 63.4 MB
  String get sizeText {
    if (apkSize <= 0) return '未知大小';
    const mb = 1024 * 1024;
    if (apkSize >= 1024 * mb) {
      return '${(apkSize / (1024 * mb)).toStringAsFixed(1)} GB';
    }
    return '${(apkSize / mb).toStringAsFixed(1)} MB';
  }
}

/// 把版本号拆成 [major, minor, patch]（容忍 v 前缀 / 预发布后缀）
List<int> versionSegments(String version) {
  final out = <int>[];
  for (final part in version.split('.')) {
    final m = RegExp(r'\d+').firstMatch(part);
    out.add(m == null ? 0 : int.parse(m.group(0)!));
    if (out.length == 3) break;
  }
  while (out.length < 3) {
    out.add(0);
  }
  return out;
}

/// latest 是否比 current 新（严格大于）
bool versionIsNewer(String latest, String current) {
  final a = versionSegments(latest);
  final b = versionSegments(current);
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

/// 解析 GitHub `releases/latest` 的 JSON；数据不完整时返回 null。
///
/// 资产选择：优先名字里带版本号的 .apk，否则取第一个 .apk；
/// 一个资产都没有时按约定文件名拼出下载地址（仍可走镜像）。
AppRelease? parseLatestRelease(Map<String, dynamic> json) {
  final tag = (json['tag_name'] as String?)?.trim() ?? '';
  if (tag.isEmpty) return null;
  final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
  if (version.isEmpty) return null;

  Map<Object?, Object?>? chosen;
  final assets = (json['assets'] as List?) ?? const [];
  for (final raw in assets) {
    if (raw is! Map) continue;
    final name = ((raw['name'] as String?) ?? '').toLowerCase();
    if (!name.endsWith('.apk')) continue;
    chosen = raw.cast<Object?, Object?>();
    if (name.contains(version.toLowerCase())) break;
  }

  var directUrl = (chosen?['browser_download_url'] as String?)?.trim() ?? '';
  if (directUrl.isEmpty) {
    directUrl = 'https://github.com/${AppConstants.githubRepo}'
        '/releases/download/$tag/${AppConstants.apkAssetPrefix}$version.apk';
  }
  final parsedDirect = Uri.tryParse(directUrl);
  if (parsedDirect == null) return null;

  var fileName = (chosen?['name'] as String?)?.trim() ?? '';
  if (fileName.isEmpty) {
    fileName = parsedDirect.pathSegments.isEmpty
        ? '${AppConstants.apkAssetPrefix}$version.apk'
        : parsedDirect.pathSegments.last;
  }
  final safeName = p.basename(fileName).replaceAll(RegExp(r'[^\w.\-]'), '_');
  final apkFileName =
      safeName.toLowerCase().endsWith('.apk') ? safeName : '$safeName.apk';

  final pageRaw = (json['html_url'] as String?)?.trim();
  final publishedRaw = (json['published_at'] as String?)?.trim();

  return AppRelease(
    version: version,
    tagName: tag,
    notes: ((json['body'] as String?) ?? '').trim(),
    pageUrl: (pageRaw != null && pageRaw.isNotEmpty)
        ? (Uri.tryParse(pageRaw) ?? Uri.parse(AppConstants.releasesPage))
        : Uri.parse(AppConstants.releasesPage),
    apkFileName: apkFileName,
    directApkUrl: parsedDirect,
    apkUrl: Uri.parse('${AppConstants.updateProxyPrefix}$directUrl'),
    apkSize: (chosen?['size'] as num?)?.toInt() ?? 0,
    publishedAt:
        publishedRaw == null ? null : DateTime.tryParse(publishedRaw),
  );
}

/// 应用更新服务：检查 GitHub Release → 经 gh-proxy 下载 → 校验 → 拉起安装
///
/// 单例 + [ChangeNotifier]，更新弹窗与设置页都监听它渲染状态。
class UpdateService extends ChangeNotifier {
  UpdateService._();
  static final UpdateService instance = UpdateService._();

  static const String _userAgent = 'ShiJian-Updater/1.0 (Android)';

  UpdatePhase phase = UpdatePhase.idle;

  /// 最近一次检查到的 Release（即使已是最新也会保留，方便展示）
  AppRelease? release;

  /// 状态文案（失败原因 / 提示）
  String? message;

  /// 下载进度 0~1
  double progress = 0;
  int receivedBytes = 0;
  int totalBytes = 0;

  /// 已下载且校验通过的安装包路径
  String? apkPath;

  /// 安装包校验结果
  ApkInfo? apkInfo;

  /// 当前结果是否已经弹过窗（避免自动检查重复弹）
  bool prompted = false;

  /// 更新弹窗是否正在展示（宿主据此避免重复弹）
  bool dialogOpen = false;

  bool _cancelRequested = false;
  DateTime? _lastProgressNotify;

  bool get hasUpdate =>
      release != null && versionIsNewer(release!.version, AppConstants.appVersion);

  bool get isDownloading => phase == UpdatePhase.downloading;

  bool get readyToInstall =>
      phase == UpdatePhase.downloaded && apkPath != null;

  String get progressText {
    if (totalBytes <= 0) return '${(progress * 100).toStringAsFixed(0)}%';
    final done = receivedBytes / (1024 * 1024);
    final all = totalBytes / (1024 * 1024);
    return '${done.toStringAsFixed(1)} / ${all.toStringAsFixed(1)} MB';
  }

  /// 检查最新版本；返回是否发现更新。
  ///
  /// [manual] 为 true 时失败会写明确提示（自动检查静默失败）。
  Future<bool> check({bool manual = false}) async {
    if (phase == UpdatePhase.checking || phase == UpdatePhase.downloading) {
      return hasUpdate;
    }
    phase = UpdatePhase.checking;
    message = null;
    prompted = false;
    notifyListeners();
    try {
      final json = await _fetchLatestJson();
      final parsed = parseLatestRelease(json);
      if (parsed == null) {
        throw const FormatException('Release 数据不完整');
      }
      // 换了新版本就清掉上一版的下载缓存状态
      if (release?.version != parsed.version) {
        apkPath = null;
        apkInfo = null;
        progress = 0;
        receivedBytes = 0;
        totalBytes = 0;
      }
      release = parsed;
      if (hasUpdate) {
        phase = UpdatePhase.available;
        message = '发现新版本 ${parsed.version}';
        notifyListeners();
        return true;
      }
      phase = UpdatePhase.upToDate;
      message = '已是最新版本';
      notifyListeners();
      return false;
    } catch (e) {
      phase = UpdatePhase.failed;
      message = manual ? '检查更新失败，请检查网络后重试' : null;
      debugPrint('UpdateService.check failed: $e');
      notifyListeners();
      return false;
    }
  }

  /// 先走 gh-proxy 镜像接口，失败再直连 GitHub
  Future<Map<String, dynamic>> _fetchLatestJson() async {
    final uris = <Uri>[
      Uri.parse(
          '${AppConstants.updateProxyPrefix}${AppConstants.latestReleaseApi}'),
      Uri.parse(AppConstants.latestReleaseApi),
    ];
    Object? lastError;
    for (final uri in uris) {
      try {
        final resp = await http.get(
          uri,
          headers: const {
            'Accept': 'application/vnd.github+json',
            'User-Agent': _userAgent,
          },
        ).timeout(const Duration(seconds: 12));
        if (resp.statusCode != 200) {
          throw HttpException('HTTP ${resp.statusCode}', uri: uri);
        }
        final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
        if (decoded is Map<String, dynamic>) return decoded;
        throw const FormatException('返回内容不是 JSON 对象');
      } catch (e) {
        lastError = e;
        debugPrint('UpdateService: 获取 Release 失败（$uri）-> $e');
      }
    }
    throw lastError ?? Exception('网络不可用');
  }

  /// 下载安装包到应用缓存目录（先镜像、后直连），完成后校验签名。
  Future<bool> download() async {
    final r = release;
    if (r == null || phase == UpdatePhase.downloading) return false;
    _cancelRequested = false;
    phase = UpdatePhase.downloading;
    progress = 0;
    receivedBytes = 0;
    totalBytes = r.apkSize;
    message = '正在下载 ${r.version}…';
    apkPath = null;
    apkInfo = null;
    notifyListeners();

    File? file;
    try {
      final dir = Directory(p.join((await getTemporaryDirectory()).path, 'update'));
      await dir.create(recursive: true);
      file = File(p.join(dir.path, r.apkFileName));
    } catch (e) {
      phase = UpdatePhase.failed;
      message = '无法创建下载文件：$e';
      notifyListeners();
      return false;
    }

    final candidates = <Uri>[r.apkUrl];
    if (r.directApkUrl.toString() != r.apkUrl.toString()) {
      candidates.add(r.directApkUrl);
    }
    Object? lastError;
    for (final uri in candidates) {
      try {
        await _downloadTo(uri, file);
        final info = await ApkInstaller.inspectApk(file.path);
        final error = _verifyApk(info, r);
        if (error != null) {
          await _deleteQuietly(file);
          lastError = error;
          if (_cancelRequested) break;
          continue;
        }
        apkInfo = info;
        apkPath = file.path;
        phase = UpdatePhase.downloaded;
        progress = 1;
        message = '下载完成，准备安装';
        notifyListeners();
        return true;
      } catch (e) {
        lastError = e;
        await _deleteQuietly(file);
        if (_cancelRequested) break;
      }
    }
    phase = UpdatePhase.failed;
    message = _cancelRequested
        ? '已取消下载'
        : '下载失败：${_shortError(lastError)}';
    notifyListeners();
    return false;
  }

  /// 校验安装包：包名、版本、签名必须和当前应用一致
  String? _verifyApk(ApkInfo? info, AppRelease r) {
    if (info == null) return '安装包无法解析';
    if (info.packageName != AppConstants.appPackageName) {
      return '安装包包名不符（${info.packageName}）';
    }
    if (!info.sameSignature) {
      return '安装包签名与当前应用不一致，已拦截';
    }
    if (info.versionName != r.version) {
      return '安装包版本不符（${info.versionName}）';
    }
    return null;
  }

  Future<void> _downloadTo(Uri uri, File file) async {
    final client = http.Client();
    IOSink? sink;
    try {
      final req = http.Request('GET', uri)
        ..headers['User-Agent'] = _userAgent;
      final resp =
          await client.send(req).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      totalBytes = resp.contentLength ?? totalBytes;
      sink = file.openWrite();
      await for (final chunk
          in resp.stream.timeout(const Duration(seconds: 30))) {
        if (_cancelRequested) throw const _DownloadCanceled();
        sink.add(chunk);
        receivedBytes += chunk.length;
        progress = totalBytes > 0
            ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
            : 0.0;
        final now = DateTime.now();
        if (_lastProgressNotify == null ||
            now.difference(_lastProgressNotify!) >=
                const Duration(milliseconds: 200)) {
          _lastProgressNotify = now;
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (totalBytes > 0 && receivedBytes < totalBytes) {
        throw const HttpException('下载不完整');
      }
    } finally {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      client.close();
    }
  }

  /// 取消下载（弹窗上的「取消」按钮）
  void cancelDownload() {
    if (phase == UpdatePhase.downloading) {
      _cancelRequested = true;
    }
  }

  /// 安装：无安装权限时先打开系统授权页，返回 [InstallOutcome.permissionRequired]
  Future<InstallOutcome> install() async {
    final path = apkPath;
    if (path == null) return InstallOutcome.failed;
    if (!await ApkInstaller.canRequestPackageInstalls()) {
      await ApkInstaller.openInstallPermissionSettings();
      return InstallOutcome.permissionRequired;
    }
    return ApkInstaller.installApk(path);
  }

  /// 下载失败时打开 GitHub 发布页手动下载
  Future<bool> openReleasePage() async {
    final url = release?.pageUrl.toString() ?? AppConstants.releasesPage;
    return ApkInstaller.openUrl(url);
  }

  /// 启动时清理上次没装成功的安装包缓存（正在下载或待安装时不动）
  Future<void> cleanupStaleDownloads() async {
    if (phase == UpdatePhase.downloading || readyToInstall) return;
    try {
      final dir =
          Directory(p.join((await getTemporaryDirectory()).path, 'update'));
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// 删除已下载的安装包（重试 / 放弃时清理缓存）
  Future<void> discardDownload() async {
    final path = apkPath;
    apkPath = null;
    apkInfo = null;
    if (path != null) await _deleteQuietly(File(path));
    if (phase == UpdatePhase.downloaded) {
      phase = hasUpdate ? UpdatePhase.available : UpdatePhase.idle;
      progress = 0;
      receivedBytes = 0;
      totalBytes = 0;
      notifyListeners();
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  String _shortError(Object? error) {
    final text = error?.toString() ?? '未知错误';
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }
}

class _DownloadCanceled implements Exception {
  const _DownloadCanceled();
  @override
  String toString() => '已取消';
}
