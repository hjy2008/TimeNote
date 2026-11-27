import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// ─────────────────────────────────────────────────────────────
/// 卡片样式控件：半透明填充 + 细描边 + 轻投影。
/// 液态玻璃效果（模糊 / 折射 / 着色器 / 液态按压物理）已全部移除。
///
/// blur / tint / refract / shadow 为历史兼容参数：
///   blur 与 refract 被忽略；tint 仅参与填充不透明度。
/// ─────────────────────────────────────────────────────────────
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  // 兼容旧调用点的参数
  final double blur; // 忽略
  final double tint;
  final bool refract; // 忽略
  final bool shadow;

  // 长按菜单接线（如 ScheduleCard 的 GlassMenu）
  final void Function(Rect globalRect)? onLongPressStart;
  final void Function(Offset globalPos)? onLongPressMove;
  final void Function(Offset globalPos)? onLongPressEnd;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.tint = 0.18,
    this.blur = 0,
    this.refract = false,
    this.shadow = true,
    this.onTap,
    this.onLongPressStart,
    this.onLongPressMove,
    this.onLongPressEnd,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final fill = dark
        ? Colors.white.withOpacity(0.06 + 0.10 * tint.clamp(0.0, 0.5))
        : Colors.white.withOpacity(0.52 + 0.12 * tint.clamp(0.0, 0.5));
    final border =
        dark ? Colors.white.withOpacity(0.14) : AppTheme.ink.withOpacity(0.10);

    Widget card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: dark
                      ? Colors.black.withOpacity(0.30)
                      : Colors.black.withOpacity(0.08),
                  blurRadius: 20,
                  offset: Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: child,
    );

    final longPress = onLongPressStart != null ||
        onLongPressMove != null ||
        onLongPressEnd != null;
    if (onTap == null && !longPress) return card;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPressStart: onLongPressStart == null
          ? null
          : (d) {
              final ro = context.findRenderObject();
              final rect = ro is RenderBox && ro.hasSize
                  ? ro.localToGlobal(Offset.zero) & ro.size
                  : Rect.zero;
              onLongPressStart!(rect);
            },
      onLongPressMoveUpdate: onLongPressMove == null
          ? null
          : (d) => onLongPressMove!(d.globalPosition),
      onLongPressEnd:
          onLongPressEnd == null ? null : (d) => onLongPressEnd!(d.globalPosition),
      child: card,
    );
  }
}

/// 背景高频细节：极淡的点阵，给纯渐变背景增加一点质感。
class _BackdropDetailPainter extends CustomPainter {
  final bool dark;
  const _BackdropDetailPainter({this.dark = true});

  @override
  void paint(Canvas canvas, Size size) {
    const step = 40.0;
    final points = <Offset>[];
    for (double y = 16; y < size.height; y += step) {
      for (double x = 16; x < size.width; x += step) {
        points.add(Offset(x, y));
      }
    }
    final dot = Paint()
      ..color = dark ? const Color(0x07FFFFFF) : const Color(0x0A141821)
      ..strokeWidth = 2.0
      ..strokeCap = ui.StrokeCap.round;
    canvas.drawPoints(ui.PointMode.points, points, dot);
  }

  @override
  bool shouldRepaint(covariant _BackdropDetailPainter old) => old.dark != dark;
}

/// 静态背景：渐变 + 极淡点阵 + 暗角，深浅色自适应。
/// 完全静态、零动画、零离屏捕获。
class GlassBackground extends StatelessWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient:
            dark ? AppTheme.backgroundGradient : AppTheme.backgroundGradientLight,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 高频细节点阵
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _BackdropDetailPainter(dark: dark)),
            ),
          ),
          // 暗角：制造纵深，同时压住四角让视线居中
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.25),
                    radius: 1.2,
                    colors: [
                      Colors.transparent,
                      Colors.black.withOpacity(dark ? 0.38 : 0.14),
                    ],
                    stops: const [0.5, 1.0],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
