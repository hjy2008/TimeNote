import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 液态玻璃 FragmentProgram 着色器封装。
/// shader 资源见 shaders/*.frag，需在 pubspec 的 flutter.shaders 中声明。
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

/// 叠在模糊玻璃层之上的高光着色器层（非折射模式）
///
/// **无逐帧动画**：去掉波浪光带后着色器不含时间维，因此不再持有
/// AnimationController。原先每个可见玻璃控件都要 30 次/秒重建
/// CustomPaint 并重绘 GPU；现在静止时完全不重绘，
/// 只在按压（uPress）或参数变化时重绘。
class GlassShaderOverlay extends StatefulWidget {
  final double radius;
  final Color tint;
  final double highlight;

  /// 光线传播方向；取负后指向光源（默认左上 30° 入射）
  final Offset lightDir;

  /// 按压中心（控件局部坐标）
  final Offset pressPos;

  /// 按压强度（-0.55..1.30，松手回弹可短暂为负）
  final double press;

  const GlassShaderOverlay({
    super.key,
    required this.radius,
    this.tint = const Color(0xFF8FB4FF),
    this.highlight = 1.0,
    this.lightDir = const Offset(0.866, 0.5),
    this.pressPos = const Offset(-9999, -9999),
    this.press = 0,
  });

  @override
  State<GlassShaderOverlay> createState() => _GlassShaderOverlayState();
}

class _GlassShaderOverlayState extends State<GlassShaderOverlay> {
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _shader = LiquidGlassShader.createShader();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return const SizedBox.shrink();
    return CustomPaint(
      size: Size.infinite,
      painter: _GlassShaderPainter(
        shader: shader,
        radius: widget.radius,
        tint: widget.tint,
        highlight: widget.highlight,
        lightDir: widget.lightDir,
        pressPos: widget.pressPos,
        press: widget.press,
      ),
    );
  }
}

class _GlassShaderPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final double radius;
  final Color tint;
  final double highlight;
  final Offset lightDir;
  final Offset pressPos;
  final double press;

  _GlassShaderPainter({
    required this.shader,
    required this.radius,
    required this.tint,
    required this.highlight,
    required this.lightDir,
    required this.pressPos,
    required this.press,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final argb = tint.value;
    final r = ((argb >> 16) & 0xFF) / 255.0;
    final g = ((argb >> 8) & 0xFF) / 255.0;
    final b = (argb & 0xFF) / 255.0;

    // uniform 顺序:
    // uSize(0,1) uRadius(2) uTint(3,4,5) uHighlight(6)
    // uLightDir(7,8) uPressPos(9,10) uPress(11)
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, radius);
    shader.setFloat(3, r);
    shader.setFloat(4, g);
    shader.setFloat(5, b);
    shader.setFloat(6, highlight);
    shader.setFloat(7, lightDir.dx);
    shader.setFloat(8, lightDir.dy);
    shader.setFloat(9, pressPos.dx);
    shader.setFloat(10, pressPos.dy);
    shader.setFloat(11, press.clamp(-0.55, 1.30));

    final paint = Paint()..shader = shader;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _GlassShaderPainter old) =>
      old.radius != radius ||
      old.tint != tint ||
      old.highlight != highlight ||
      old.lightDir != lightDir ||
      old.pressPos != pressPos ||
      old.press != press;
}
