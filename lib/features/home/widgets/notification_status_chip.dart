import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../services/background/message_guard.dart';

const _green = Color(0xFF00C2A8);
const _amber = Color(0xFFFF9F0A);
const _red = Color(0xFFFF6B6B);

/// 通知服务三态
enum _Tone { good, warn, bad }

Color _toneColor(_Tone tone) => switch (tone) {
      _Tone.good => _green,
      _Tone.warn => _amber,
      _Tone.bad => _red,
    };

/// 日程主页顶部的「通知服务状态」小条。
///
/// 显示三态：
/// - 通知使用权未开启（红）：没有它时笺读不到任何通知；
/// - 已授权但监听未连接（黄）：App 更新后常见，系统没把监听服务绑上；
/// - 通知监听已连接（绿）：通知链路正常。
///
/// 点按 = 重新查询系统状态（[MessageGuardController.load]）。如果已授权但
/// 监听没连上，还会自动请求系统重绑（[MessageGuardController.rebindListener]），
/// 等 [healDelay] 后再查一次，把最新状态刷新到小条上；同一时刻只发一轮
/// 查询（防连点 / 重复请求）。
class NotificationStatusChip extends StatefulWidget {
  /// 消息保障状态控制器（默认全局单例，测试可注入假控制器）
  final MessageGuardController? controller;

  /// 自动重连后等待系统绑定生效、再刷新状态的时长（测试里设为 0）
  final Duration healDelay;

  const NotificationStatusChip({
    super.key,
    this.controller,
    this.healDelay = const Duration(milliseconds: 1200),
  });

  @override
  State<NotificationStatusChip> createState() =>
      _NotificationStatusChipState();
}

class _NotificationStatusChipState extends State<NotificationStatusChip>
    with WidgetsBindingObserver {
  MessageGuardController get _controller =>
      widget.controller ?? MessageGuardController.instance;

  /// 正在刷新状态的 UI 标记（按钮置灰 + 文案反馈）
  bool _refreshing = false;

  /// 串行化刷新：同一时刻只跑一轮查询，连点 / 前台恢复复用同一个 future
  Future<void>? _refreshFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 首帧渲染后再查真实状态，避免 build 期间 setState。
    // 不主动重连：进 App 时原生 onResume 已做自愈，这里只负责显示当前状态；
    // 用户点按才触发刷新 / 自动重连。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refresh(autoHeal: false);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统「通知使用权」页返回 / App 回到前台：重新查询一次显示最新状态
    if (state == AppLifecycleState.resumed) _refresh(autoHeal: false);
  }

  /// 重新查询通知服务状态；[autoHeal] 为 true 且「已授权但监听未连接」时，
  /// 自动请求系统重绑并稍后重查一次。
  Future<void> _refresh({bool autoHeal = true}) {
    final running = _refreshFuture;
    if (running != null) return running;
    final future = _doRefresh(autoHeal: autoHeal);
    _refreshFuture = future;
    future.whenComplete(() {
      if (identical(_refreshFuture, future)) _refreshFuture = null;
    });
    return future;
  }

  Future<void> _doRefresh({required bool autoHeal}) async {
    if (!mounted) return;
    setState(() => _refreshing = true);
    try {
      await _controller.load();
      if (!mounted) return;
      if (autoHeal &&
          _controller.notificationAccess &&
          !_controller.listenerConnected) {
        // 已授权但系统没把监听服务绑上：请求重绑，稍等再查一次
        await _controller.rebindListener();
        await Future<void>.delayed(widget.healDelay);
        if (!mounted) return;
        await _controller.load();
      }
    } catch (_) {
      // 查询 / 重连失败不阻塞页面：保留上一次状态，下次点按再试
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _onTap() {
    HapticFeedback.selectionClick();
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        // 首次进入还没拿到系统状态时给中性文案，避免先闪一下「未授权」红条
        final checking = _controller.loading && !_refreshing;
        final tone = !_controller.notificationAccess
            ? _Tone.bad
            : (_controller.listenerConnected ? _Tone.good : _Tone.warn);
        final color = checking ? context.fg(0.45) : _toneColor(tone);
        final label = _refreshing
            ? '正在刷新通知状态…'
            : checking
                ? '正在检查通知状态…'
                : switch (tone) {
                    _Tone.bad => '通知使用权未开启',
                    _Tone.warn => '通知监听未连接',
                    _Tone.good => '通知监听已连接',
                  };
        final icon = _refreshing
            ? Icons.refresh_rounded
            : switch (tone) {
                _Tone.bad => Icons.notifications_off_rounded,
                _Tone.warn => Icons.notifications_paused_rounded,
                _Tone.good => Icons.notifications_active_rounded,
              };
        return Align(
          alignment: Alignment.centerLeft,
          child: GlassCard(
            key: const ValueKey('notification-status-chip'),
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            onTap: _refreshing ? null : _onTap,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1,
                      fontWeight: FontWeight.w500,
                      color: context.fg(0.72),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // 刷新入口：点按小条即刷新；刷新期间图标持续旋转
                _SpinningRefreshIcon(
                  spinning: _refreshing,
                  color: _refreshing ? color : context.fg(0.45),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 小条右侧的刷新图标：刷新中每 0.9 秒转一圈，结束后缓停到整圈位置，
/// 不会出现「转一半突然跳回去」的顿挫。
class _SpinningRefreshIcon extends StatefulWidget {
  final bool spinning;
  final Color color;

  const _SpinningRefreshIcon({required this.spinning, required this.color});

  @override
  State<_SpinningRefreshIcon> createState() => _SpinningRefreshIconState();
}

class _SpinningRefreshIconState extends State<_SpinningRefreshIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _SpinningRefreshIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning == oldWidget.spinning) return;
    if (widget.spinning) {
      _spin.repeat();
    } else {
      _settle();
    }
  }

  /// 停止时把当前角度补到整圈，图标平滑归位
  Future<void> _settle() async {
    final from = _spin.value;
    _spin.stop();
    _spin.value = from;
    try {
      await _spin.animateTo(
        1,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    } finally {
      if (mounted) _spin.value = 0;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
        key: const ValueKey('notification-refresh-spin'),
        turns: _spin,
        child: Icon(Icons.refresh_rounded, size: 14, color: widget.color),
      );
}
