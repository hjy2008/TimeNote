import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 液态玻璃 FragmentProgram 着色器封装。
/// shader 资源见 shaders/liquid_glass.frag，需在 pubspec 的 flutter.shaders 中声明。
class LiquidGlassShader {
  LiquidGlassShader._();
  static ui.FragmentProgram? _highlight;
  static ui.FragmentProgram? _refraction;

  /// 应用启动时预加载（main() 中 await 调用）；失败则自动回退。
  static Future<void> load() async {
    if (_highlight == null) {
      try {
        _highlight =
            await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
      } catch (_) {
        _highlight = null;
      }
    }
    if (_refraction == null) {
      try {
        _refraction =
            await ui.FragmentProgram.fromAsset('shaders/glass_refraction.frag');
      } catch (_) {
        _refraction = null;
      }
    }
  }

  static bool get available => _highlight != null;
  static ui.FragmentShader? createShader() => _highlight?.fragmentShader();

  /// 真实背景折射着色器（需配合 setImageSampler 传入背景纹理）
  static ui.FragmentShader? createRefractionShader() =>
      _refraction?.fragmentShader();
}

/// 叠在模糊玻璃层之上的高光着色器层（自带时间动画）
class GlassShaderOverlay extends StatefulWidget {
  final double radius;
  final Color tint;
  final double highlight;
  const GlassShaderOverlay({
    super.key,
    required this.radius,
    this.tint = const Color(0xFF8FB4FF),
    this.highlight = 1.0,
  });

  @override
  State<GlassShaderOverlay> createState() => _GlassShaderOverlayState();
}

class _GlassShaderOverlayState extends State<GlassShaderOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _shader = LiquidGlassShader.createShader();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return CustomPaint(
          size: Size.infinite,
          painter: _GlassShaderPainter(
            shader: shader,
            time: _controller.value * 12.0,
            radius: widget.radius,
            tint: widget.tint,
            highlight: widget.highlight,
          ),
        );
      },
    );
  }
}

class _GlassShaderPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final double time;
  final double radius;
  final Color tint;
  final double highlight;

  _GlassShaderPainter({
    required this.shader,
    required this.time,
    required this.radius,
    required this.tint,
    required this.highlight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final argb = tint.value;
    final r = ((argb >> 16) & 0xFF) / 255.0;
    final g = ((argb >> 8) & 0xFF) / 255.0;
    final b = (argb & 0xFF) / 255.0;

    // uniform 顺序: uSize(0,1) uTime(2) uRadius(3) uTint(4,5,6) uHighlight(7)
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, time);
    shader.setFloat(3, radius);
    shader.setFloat(4, r);
    shader.setFloat(5, g);
    shader.setFloat(6, b);
    shader.setFloat(7, highlight);

    final paint = Paint()..shader = shader;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _GlassShaderPainter old) =>
      old.time != time ||
      old.radius != radius ||
      old.tint != tint ||
      old.highlight != highlight;
}
