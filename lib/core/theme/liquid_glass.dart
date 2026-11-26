import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'animations.dart';
import 'app_theme.dart';
import 'glass_shader.dart';

/// ─────────────────────────────────────────────────────────────
/// 液态玻璃卡片（iOS 26 "Liquid Glass" 风格近似实现）
///
/// 组成：
///   1. 背景模糊（BackdropFilter + ImageFilter.blur）—— 透出下层色彩
///   2. 半透明渐变玻璃着色（顶部更亮）
///   3. 高光描边（线性渐变 shader 的 1px 边框，模拟镜面反射）
///   4. 柔和投影
/// 说明：真正的折射/色散需 fragment shader，这里用「模糊+高光+着色」达到视觉近似，
///      如需极致效果可在 BackdropFilter 下接入自定义 FragmentProgram。
/// ─────────────────────────────────────────────────────────────
class LiquidGlass extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final double tint;
  final bool shadow;
  final VoidCallback? onTap;

  const LiquidGlass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.blur = 22,
    this.tint = 0.18,
    this.shadow = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);

    Widget glass = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Stack(
          children: [
            // 玻璃着色
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withOpacity(tint),
                      Colors.white.withOpacity(tint * 0.22),
                    ],
                  ),
                ),
              ),
            ),
            // 内容
            Padding(padding: padding, child: child),
            // 高光描边
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _SpecularBorderPainter(radius: radius),
                ),
              ),
            ),
            // 着色器高光（边缘反射 / 镜面 / 流动光带 / 折射波纹）
            Positioned.fill(
              child: IgnorePointer(
                child: GlassShaderOverlay(radius: radius),
              ),
            ),
          ],
        ),
      ),
    );

    if (shadow) {
      glass = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
            // 极淡的内发光
            BoxShadow(
              color: Colors.white.withOpacity(0.04),
              blurRadius: 2,
              spreadRadius: 1,
            ),
          ],
        ),
        child: glass,
      );
    }

    if (onTap != null) {
      glass = PressableScale(onTap: onTap, child: glass);
    }
    return glass;
  }
}

/// 高光描边：沿圆角矩形绘制一条左上亮、右下略亮的渐变边
class _SpecularBorderPainter extends CustomPainter {
  final double radius;
  const _SpecularBorderPainter({required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.75),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xD9FFFFFF), // 左上强高光
          Color(0x14FFFFFF),
          Color(0x66FFFFFF), // 右下反光
        ],
        stops: [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _SpecularBorderPainter oldDelegate) =>
      oldDelegate.radius != radius;
}

/// 动态渐变背景：几团缓慢漂移的模糊光晕，为玻璃提供可折射的色彩
class GlassBackground extends StatefulWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  State<GlassBackground> createState() => _GlassBackgroundState();
}

class _GlassBackgroundState extends State<GlassBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: const Duration(seconds: 18))
          ..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _blob({
    double? top,
    double? left,
    double? right,
    double? bottom,
    required double size,
    required Color color,
    required double opacity,
  }) {
    return Positioned(
      top: top,
      left: left,
      right: right,
      bottom: bottom,
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 70, sigmaY: 70),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withOpacity(opacity),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value * 2 * math.pi;
          return Stack(
            children: [
              _blob(
                top: 60 + 50 * math.sin(t),
                left: -60 + 40 * math.cos(t),
                size: 320,
                color: AppTheme.accent,
                opacity: 0.45,
              ),
              _blob(
                top: 380 + 60 * math.cos(t),
                right: -80 + 50 * math.sin(t),
                size: 360,
                color: AppTheme.accentAlt,
                opacity: 0.42,
              ),
              _blob(
                bottom: 40,
                left: 100 + 70 * math.sin(t * 0.8),
                size: 300,
                color: const Color(0xFF00C2A8),
                opacity: 0.28,
              ),
              // 暗角：增强纵深与玻璃对比
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, -0.2),
                        radius: 1.15,
                        colors: [
                          Colors.transparent,
                          Colors.black.withOpacity(0.42),
                        ],
                        stops: const [0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              if (child != null) Positioned.fill(child: child),
            ],
          );
        },
        child: widget.child,
      ),
    );
  }
}
