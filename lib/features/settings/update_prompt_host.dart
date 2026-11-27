import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../data/local/app_database.dart';
import '../../services/update/update_service.dart';
import 'update_dialog.dart';

/// 启动自动检查更新的宿主（包在主页外层）。
///
/// 首帧后等几秒静默检查 GitHub Release，24 小时内最多检查一次；
/// 发现新版本时自动弹出更新弹窗。设置里关掉「自动检查更新」后不再触发，
/// 用户点了「稍后」的版本也不会再自动打扰。
class UpdatePromptHost extends StatefulWidget {
  final Widget child;

  /// 启动后延迟多久再检查（避免和首屏动画抢资源）
  final Duration initialDelay;

  const UpdatePromptHost({
    super.key,
    required this.child,
    this.initialDelay = const Duration(seconds: 3),
  });

  @override
  State<UpdatePromptHost> createState() => _UpdatePromptHostState();
}

class _UpdatePromptHostState extends State<UpdatePromptHost> {
  static const String _lastCheckKey = 'update_last_check';
  static const Duration _minInterval = Duration(hours: 24);

  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    // 清理上次没装成功的安装包缓存（63MB 不要一直占着）
    UpdateService.instance.cleanupStaleDownloads();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoCheck());
  }

  Future<void> _autoCheck() async {
    await Future<void>.delayed(widget.initialDelay);
    if (!mounted) return;
    if (!AppSettings.instance.autoUpdateCheck) return;

    final service = UpdateService.instance;
    // 用户可能刚好手动点了检查：不要重复请求
    if (service.phase != UpdatePhase.idle &&
        service.phase != UpdatePhase.upToDate &&
        service.phase != UpdatePhase.failed) {
      return;
    }
    if (!await _dueForCheck()) return;

    final available = await service.check();
    if (!mounted) return;
    if (service.phase == UpdatePhase.upToDate) {
      await _markChecked();
      return;
    }
    if (!available) return; // 网络失败：不记时间，下次启动重试
    await _markChecked();
    if (!mounted || service.dialogOpen) return;

    final latest = service.release?.version;
    if (latest == null) return;
    if (AppSettings.instance.skippedUpdateVersion == latest) return;
    await showUpdateDialog(context, auto: true);
  }

  Future<bool> _dueForCheck() async {
    try {
      final raw = await AppDatabase.instance.getSetting(_lastCheckKey);
      if (raw == null || raw.isEmpty) return true;
      final last = DateTime.tryParse(raw);
      if (last == null) return true;
      return DateTime.now().difference(last) >= _minInterval;
    } catch (_) {
      return false;
    }
  }

  Future<void> _markChecked() async {
    try {
      await AppDatabase.instance
          .setSetting(_lastCheckKey, DateTime.now().toIso8601String());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
