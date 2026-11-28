import 'package:flutter/material.dart';

/// 平滑页面转场：淡入 + 轻微上滑 + 微缩放（iOS 风格）
class GlassPageRoute<T> extends PageRouteBuilder<T> {
  final Widget page;
  GlassPageRoute({required this.page})
      : super(
          pageBuilder: (_, __, ___) => page,
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final slide = Tween<Offset>(
              begin: const Offset(0, 0.045),
              end: Offset.zero,
            ).animate(curved);
            final scale = Tween<double>(begin: 0.975, end: 1.0).animate(curved);
            // 背景页轻微缩小 + 变暗，形成纵深
            final secScale = Tween<double>(begin: 1.0, end: 0.96)
                .animate(CurvedAnimation(
                    parent: secondaryAnimation, curve: Curves.easeOut));
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: slide,
                child: ScaleTransition(
                  scale: scale,
                  child: ScaleTransition(scale: secScale, child: child),
                ),
              ),
            );
          },
        );
}

/// 入场动画：延迟 + 淡入 + 上滑（可选从缩小状态「生长」到原大小）。
///
/// [fromScale] < 1 时叠加 easeOutBack 的缩放生长（轻微过冲后落定），
/// 用于列表切换过滤器后卡片重新出现的效果；默认 1.0 = 只淡入上滑。
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;
  final double fromScale;
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 460),
    this.offsetY = 18,
    this.fromScale = 1.0,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;
  late final Animation<double> _grow;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    // 生长曲线允许轻微过冲（0.86 → 约 1.02 → 1.0），更像「长出来」
    _grow = CurvedAnimation(parent: _controller, curve: Curves.easeOutBack);
    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        final t = _curve.value;
        Widget content = child!;
        if (widget.fromScale != 1.0) {
          final grow = widget.fromScale + (1 - widget.fromScale) * _grow.value;
          content = Transform.scale(scale: grow, child: content);
        }
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * widget.offsetY),
            child: content,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 按压回弹：按下轻微缩小，松开回弹（给所有可点玻璃元素用）
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final VoidCallback? onLongPress;
  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.955,
  });

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
