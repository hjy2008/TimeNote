import 'package:flutter/material.dart';

/// 按住弹性放大（默认 1.3 倍）、松手弹性恢复原大小的按压缩放包装。
///
/// · 按下：easeOutBack 弹性放大（轻微过冲再落到目标倍数）；
/// · 松手 / 取消：easeOutBack 反向弹回 1.0；
/// · 不改变布局尺寸（Transform 只做绘制级缩放，不影响 Row/Stack 排版）。
class PressScale extends StatefulWidget {
  final Widget child;

  /// 可选的点击回调；长按场景（如长按进度环）可不传，仅要按压动效。
  final VoidCallback? onTap;
  final double scale;

  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 1.3,
  });

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    // 0 = 常态（绘制 1.0 倍），1 = 按到底（绘制 widget.scale 倍）。
    // 初值必须是 0：写成 1.0 会让组件一出现就停在「按到底」的 1.3 倍放大状态，
    // 要等一次按下 / 松手把控制器归零才恢复（2.11.2 修复）。
    value: 0.0,
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down() => _c.forward(from: 0);

  void _up() => _c.animateBack(
        0,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutBack,
      );

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _down(),
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t =
              CurvedAnimation(parent: _c, curve: Curves.easeOutBack).value;
          return Transform.scale(
            scale: 1.0 + (widget.scale - 1.0) * t,
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}
