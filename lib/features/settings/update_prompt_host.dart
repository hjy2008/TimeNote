import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../services/update/update_service.dart';
import 'update_dialog.dart';

/// 启动自动检查更新的宿主（包在主页外层）。
///
/// 固定行为：**每次启动都静默检查一次** GitHub Release——
/// 没有开关、没有「24 小时内只查一次」的限流；查到新版本就自动弹更新框。
/// 只有用户点了「稍后」的那个版本不再自动打扰（手动检查仍可看到）。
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

    final service = UpdateService.instance;
    // 用户可能刚好手动点了检查 / 正在下载：不要重复请求
    if (service.phase != UpdatePhase.idle &&
        service.phase != UpdatePhase.upToDate &&
        service.phase != UpdatePhase.failed) {
      return;
    }

    final available = await service.check();
    if (!mounted || !available) return; // 网络失败：静默，下次启动再查
    if (service.dialogOpen) return;

    final latest = service.release?.version;
    if (latest == null) return;
    // 同一版本点过「稍后」就不再自动弹，避免反复打扰
    if (AppSettings.instance.skippedUpdateVersion == latest) return;
    await showUpdateDialog(context, auto: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
