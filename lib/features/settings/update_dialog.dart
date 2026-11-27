import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../services/update/apk_installer.dart';
import '../../services/update/update_service.dart';

/// 打开更新弹窗。
///
/// [auto] = true 表示由启动自动检查触发（此时服务里已经拿到检查结果）；
/// false 表示用户手动点「检查更新」，弹窗会先自己请求一次。
///
/// 打开时带「生长动画」：从 0.84 倍大小带一点回弹地长到原大小 + 淡入，
/// 阶段之间（检查中 → 发现新版本 → 下载 → 安装）也会淡入淡出并平滑改变高度。
Future<void> showUpdateDialog(BuildContext context, {bool auto = false}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '更新弹窗',
    transitionDuration: const Duration(milliseconds: 340),
    pageBuilder: (_, __, ___) => UpdateDialog(auto: auto),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final fade = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final scale = Tween<double>(begin: 0.84, end: 1).animate(
        CurvedAnimation(
          parent: animation,
          // 轻微过冲：先长到略大再收住，生长更有弹性
          curve: const Cubic(0.22, 1.16, 0.36, 1),
          reverseCurve: Curves.easeInCubic,
        ),
      );
      return FadeTransition(
        opacity: fade,
        child: ScaleTransition(scale: scale, child: child),
      );
    },
  );
}

/// 更新弹窗：检查 → 发现新版本 → 下载进度 → 安装提示 → 权限引导 → 拉起安装器
class UpdateDialog extends StatefulWidget {
  final bool auto;
  const UpdateDialog({super.key, this.auto = false});

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog>
    with WidgetsBindingObserver {
  final UpdateService _svc = UpdateService.instance;

  /// 需要先授予「安装未知应用」权限
  bool _permissionPrompt = false;

  /// 已拉起系统安装器
  bool _installStarted = false;

  /// 安装相关操作的临时错误
  String? _installError;

  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _svc.dialogOpen = true;
    if (!widget.auto) {
      // 手动打开：重新检查一次（已在下载则不打扰）
      if (_svc.phase != UpdatePhase.downloading) {
        _svc.check(manual: true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _svc.dialogOpen = false;
    // 没走到安装就关掉弹窗：清掉缓存安装包，别让 63MB 常驻
    if (!_installStarted) {
      _svc.discardDownload();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统「安装未知应用」授权页返回：再确认一次权限，够了就自动继续装
    if (state == AppLifecycleState.resumed && _permissionPrompt) {
      _retryInstallAfterPermission();
    }
  }

  Future<void> _retryInstallAfterPermission() async {
    for (var i = 0; i < 5; i++) {
      if (!mounted || !_permissionPrompt) return;
      final can = await ApkInstaller.canRequestPackageInstalls();
      if (!mounted) return;
      if (can) {
        await _startInstall();
        return;
      }
      await Future.delayed(const Duration(milliseconds: 400));
    }
  }

  Future<void> _startInstall() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _installError = null;
    });
    final outcome = await _svc.install();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (outcome == InstallOutcome.started) {
        _installStarted = true;
        _permissionPrompt = false;
      } else if (outcome == InstallOutcome.permissionRequired) {
        _permissionPrompt = true;
      } else {
        _installError = '拉起安装程序失败，请重试';
      }
    });
  }

  Future<void> _postpone() async {
    final release = _svc.release;
    if (release != null && _svc.hasUpdate) {
      // 同一版本不再自动弹窗，避免每次启动都打扰
      await AppSettings.instance.setSkippedUpdateVersion(release.version);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PopScope(
      canPop: !_svc.isDownloading,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 40),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
          decoration: BoxDecoration(
            color: palette.sheetFill,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: palette.sheetBorder),
            boxShadow: [
              BoxShadow(
                color: palette.sheetShadow,
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ListenableBuilder(
            listenable: _svc,
            builder: (context, _) => AnimatedSize(
              // 阶段切换时弹窗高度平滑生长 / 收缩
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                // 检查中 / 结果 / 下载 / 安装之间淡入 + 轻微放大切换
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...previous, if (current != null) current],
                ),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.92, end: 1)
                        .animate(animation),
                    alignment: Alignment.topCenter,
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(_svc.phase),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _content(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context) {
    switch (_svc.phase) {
      case UpdatePhase.checking:
        return [
          _header(context, '检查更新'),
          const SizedBox(height: 22),
          const Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.6),
            ),
          ),
          const SizedBox(height: 16),
          _hintText(context, '正在从 GitHub 获取最新版本…'),
          const SizedBox(height: 18),
        ];
      case UpdatePhase.upToDate:
        return [
          _header(context, '检查更新'),
          _bigIcon(Icons.verified_rounded, const Color(0xFF00C2A8)),
          const SizedBox(height: 10),
          _title('已是最新版本'),
          const SizedBox(height: 6),
          _hintText(context, '当前 v${AppConstants.appVersion}，无需更新。'),
          const SizedBox(height: 18),
          _actions([
            _primaryButton('好的', () => Navigator.of(context).pop()),
          ]),
        ];
      case UpdatePhase.available:
        final r = _svc.release;
        return [
          _header(context, '发现新版本'),
          _bigIcon(Icons.system_update_rounded, const Color(0xFF0A84FF)),
          const SizedBox(height: 10),
          Row(
            children: [
              _title('v${r?.version ?? ''}'),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A84FF).withOpacity(0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('新版本',
                    style: TextStyle(
                        fontSize: 10.5,
                        color: const Color(0xFF0A84FF).withOpacity(0.95))),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _hintText(
              context, '当前 v${AppConstants.appVersion} · 安装包 ${r?.sizeText ?? ""}'),
          if ((r?.notes ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              constraints: const BoxConstraints(maxHeight: 150),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.fg(0.05),
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                child: Text(
                  r!.notes,
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.55,
                      color: context.fg(0.72)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _actions([
            _secondaryButton('稍后', _postpone),
            _primaryButton('立即更新', () => _svc.download()),
          ]),
          const SizedBox(height: 8),
          _captionText(context, '安装包经 gh-proxy.org 镜像加速下载，下载后会校验签名再安装。'),
        ];
      case UpdatePhase.downloading:
        return [
          _header(context, '正在下载更新'),
          const SizedBox(height: 20),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _svc.progress > 0 ? _svc.progress : null,
              minHeight: 8,
              backgroundColor: context.fg(0.08),
              valueColor:
                  const AlwaysStoppedAnimation<Color>(Color(0xFF0A84FF)),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('${(_svc.progress * 100).toStringAsFixed(0)}%',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.fg(0.85))),
              const Spacer(),
              Text(_svc.progressText,
                  style: TextStyle(fontSize: 12, color: context.fg(0.55))),
            ],
          ),
          const SizedBox(height: 6),
          _hintText(context, '别退出 App，下载完成后会提示安装。'),
          const SizedBox(height: 18),
          _actions([
            _secondaryButton('取消下载', () {
              _svc.cancelDownload();
            }),
          ]),
        ];
      case UpdatePhase.downloaded:
        final r = _svc.release;
        final info = _svc.apkInfo;
        return [
          _header(context, '安装新版本'),
          _bigIcon(Icons.download_done_rounded, const Color(0xFF00C2A8)),
          const SizedBox(height: 10),
          _title('下载完成，是否安装？'),
          const SizedBox(height: 6),
          _hintText(
              context, 'v${r?.version ?? ''} · ${r?.sizeText ?? ''} · 签名校验通过'),
          if (info != null && info.certSha256.isNotEmpty) ...[
            const SizedBox(height: 4),
            _captionText(
                context,
                '证书 ${info.certSha256.length > 23 ? info.certSha256.substring(0, 23) : info.certSha256}…'),
          ],
          if (_permissionPrompt) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFF9F0A).withOpacity(0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '时笺还没有「安装未知应用」权限。点下面的「去授权」打开系统开关，开启后返回会自动继续安装。',
                style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: context.fg(0.78)),
              ),
            ),
          ],
          if (_installStarted) ...[
            const SizedBox(height: 12),
            _hintText(context, '已打开系统安装程序，请按提示完成安装；装完会自动重启新版本。'),
          ],
          if (_installError != null) ...[
            const SizedBox(height: 10),
            _hintText(context, _installError!, color: const Color(0xFFFF6B6B)),
          ],
          const SizedBox(height: 16),
          if (_installStarted)
            _actions([
              _primaryButton('关闭', () => Navigator.of(context).pop()),
            ])
          else if (_permissionPrompt)
            _actions([
              _secondaryButton('稍后再装', _postpone),
              _primaryButton(
                '去授权',
                _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        await ApkInstaller.openInstallPermissionSettings();
                        if (mounted) setState(() => _busy = false);
                      },
              ),
            ])
          else
            _actions([
              _secondaryButton('稍后再装', _postpone),
              _primaryButton('立即安装', _busy ? null : _startInstall),
            ]),
        ];
      case UpdatePhase.failed:
        return [
          _header(context, '更新'),
          _bigIcon(Icons.cloud_off_rounded, const Color(0xFFFF6B6B)),
          const SizedBox(height: 10),
          _title('没能完成更新'),
          const SizedBox(height: 6),
          _hintText(context, _svc.message ?? '请检查网络后重试。'),
          const SizedBox(height: 16),
          _actions([
            _secondaryButton('关闭', () => Navigator.of(context).pop()),
            _primaryButton('重试', () {
              if (_svc.hasUpdate) {
                _svc.download();
              } else {
                _svc.check(manual: true);
              }
            }),
          ]),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => _svc.openReleasePage(),
            child: Text('打不开？去 GitHub 发布页手动下载',
                style: TextStyle(
                    fontSize: 12,
                    color: const Color(0xFF0A84FF).withOpacity(0.9))),
          ),
        ];
      case UpdatePhase.idle:
        return [
          _header(context, '检查更新'),
          const SizedBox(height: 20),
          _hintText(context, '还没有检查过。'),
          const SizedBox(height: 16),
          _actions([
            _secondaryButton('关闭', () => Navigator.of(context).pop()),
            _primaryButton('检查', () => _svc.check(manual: true)),
          ]),
        ];
    }
  }

  // ── 弹窗内的小组件 ──

  Widget _header(BuildContext context, String title) => Row(
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.fg(0.55))),
          const Spacer(),
          if (!_svc.isDownloading)
            GestureDetector(
              onTap: _postpone,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.close_rounded,
                    size: 18, color: context.fg(0.5)),
              ),
            ),
        ],
      );

  Widget _bigIcon(IconData icon, Color color) => Center(
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: color.withOpacity(0.13),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(icon, size: 28, color: color),
        ),
      );

  Widget _title(String text) => Text(text,
      style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: context.fg(0.95)));

  Widget _hintText(BuildContext context, String text, {Color? color}) =>
      Text(text,
          style: TextStyle(
              fontSize: 13, height: 1.5, color: color ?? context.fg(0.65)));

  Widget _captionText(BuildContext context, String text) => Text(text,
      style: TextStyle(fontSize: 10.5, height: 1.4, color: context.fg(0.4)));

  Widget _actions(List<Widget> children) => Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: children[i]),
          ],
        ],
      );

  Widget _primaryButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: onTap == null
                ? const Color(0xFF0A84FF).withOpacity(0.4)
                : const Color(0xFF0A84FF),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(label,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white)),
        ),
      );

  Widget _secondaryButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(color: context.fg(0.16)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: context.fg(0.75))),
        ),
      );
}
