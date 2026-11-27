import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'glass_shader.dart';

/// 背景快照：离屏捕获的背景纹理 + 其全局位置/尺寸（逻辑像素）
class BackgroundSnapshot {
  final ui.Image? image;
  final Offset origin;
  final Size size;

  const BackgroundSnapshot({
    this.image,
    this.origin = Offset.zero,
    this.size = Size.zero,
  });

  bool get ready => image != null && size.width > 0 && size.height > 0;
}

/// 向子树提供最新背景快照（供玻璃卡片做真实折射采样）
class RefractionScope
    extends InheritedNotifier<ValueNotifier<BackgroundSnapshot>> {
  const RefractionScope({
    super.key,
    required ValueNotifier<BackgroundSnapshot> notifier,
    required super.child,
  }) : super(notifier: notifier);

  static BackgroundSnapshot? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RefractionScope>()?.notifier?.value;
}

/// 真实背景折射层（Liquid Glass 2.0 光学模型）
///
/// 采样离屏背景纹理，按圆角玻璃 SDF 法线做逆幂剖面的向内折射、
/// 三通道色散、vibrancy 饱和度、有色介质染色、法线点光双瓣高光，
/// 以及按压凝胶形变。
///
/// **无逐帧动画**：去掉波浪光带后着色器不含时间维，
/// 因此不再持有 AnimationController —— 这是本层最大的开销来源
/// （原先每个可见玻璃卡都要 30 次/秒 重建 CustomPaint 并重绘 GPU）。
/// 现在只有背景快照变化时才重绘（`shouldRepaint` 比对 snapshot）。
///
/// 无快照（或着色器不可用）时绘制为空，自动回退到下方模糊玻璃。
class BackgroundRefractionLayer extends StatefulWidget {
  final double radius;
  final Color tint;

  /// 贴边最大折射位移（px，Dart 侧会按形状短边再钳一次）
  final double refractStrength;

  /// 边缘斜面带宽（px，Dart 侧按短边钳到 0.3×）
  final double bevel;

  /// 折射剖面指数：>0 为逆幂(引力透镜)，0 为平方斜面
  final double falloff;

  /// 色散强度（0–0.9）
  final double dispersion;

  /// 光线传播方向；取负后指向光源。默认左上 30° 入射
  final Offset lightDir;

  /// vibrancy 饱和度系数（1.0 = 原样）
  final double saturation;

  /// 玻璃本体染色强度（0–1）
  final double tintStrength;

  /// 按压中心（控件局部坐标）
  final Offset pressPos;

  /// 按压强度：按下→1，松手回弹可短暂为负（Dart 侧钳在 -0.55..1.30）
  final double press;

  const BackgroundRefractionLayer({
    super.key,
    required this.radius,
    this.tint = const Color(0xFFBFD0FF),
    this.refractStrength = 96,
    this.bevel = 48,
    this.falloff = 2.0,
    this.dispersion = 0.12,
    this.lightDir = const Offset(0.866, 0.5),
    this.saturation = 1.12,
    this.tintStrength = 0.12,
    this.pressPos = const Offset(-9999, -9999),
    this.press = 0,
  });

  @override
  State<BackgroundRefractionLayer> createState() =>
      _BackgroundRefractionLayerState();
}

class _BackgroundRefractionLayerState
    extends State<BackgroundRefractionLayer> {
  final GlobalKey _key = GlobalKey();
  final ui.FragmentShader? _shader =
      LiquidGlassShader.createRefractionShader();
  Rect? _globalRect;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final ro = _key.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      _globalRect = ro.localToGlobal(Offset.zero) & ro.size;
    }
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return const SizedBox.shrink();
    final snapshot = RefractionScope.of(context);
    if (snapshot == null || !snapshot.ready) return const SizedBox.shrink();
    // 快照或尺寸变了才需要重新测量全局位置
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return CustomPaint(
      key: _key,
      size: Size.infinite,
      painter: _RefractionPainter(
        shader: shader,
        radius: widget.radius,
        refract: widget.refractStrength,
        bevel: widget.bevel,
        falloff: widget.falloff,
        dispersion: widget.dispersion,
        lightDir: widget.lightDir,
        saturation: widget.saturation,
        tintStrength: widget.tintStrength,
        tint: widget.tint,
        pressPos: widget.pressPos,
        press: widget.press,
        snapshot: snapshot,
        rectGetter: () => _globalRect,
      ),
    );
  }
}

class _RefractionPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final double radius;
  final double refract;
  final double bevel;
  final double falloff;
  final double dispersion;
  final Offset lightDir;
  final double saturation;
  final double tintStrength;
  final Color tint;
  final Offset pressPos;
  final double press;
  final BackgroundSnapshot snapshot;
  final Rect? Function() rectGetter;

  _RefractionPainter({
    required this.shader,
    required this.radius,
    required this.refract,
    required this.bevel,
    required this.falloff,
    required this.dispersion,
    required this.lightDir,
    required this.saturation,
    required this.tintStrength,
    required this.tint,
    required this.pressPos,
    required this.press,
    required this.snapshot,
    required this.rectGetter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = rectGetter();
    final img = snapshot.image;
    if (rect == null || img == null || size.isEmpty) return;

    final argb = tint.value;
    final r = ((argb >> 16) & 0xFF) / 255.0;
    final g = ((argb >> 8) & 0xFF) / 255.0;
    final b = (argb & 0xFF) / 255.0;

    // 小控件自适应：斜面 / 折射按形状短边钳，避免整块都是边缘带
    // （参考 Liquid-Glass-Android 的 adaptiveLensScale，参考尺寸 110dp）
    final minDim = math.min(size.width, size.height);
    if (minDim <= 0) return;
    final bev = math.max(2.0, math.min(bevel, 0.3 * minDim));
    final refr = math.max(
        0.0,
        math.min(refract,
            0.7 * minDim * math.min(1.0, minDim / 110.0)));

    // uniform 槽位需与 glass_refraction.frag 严格一致
    shader.setFloat(0, size.width);          // uSize
    shader.setFloat(1, size.height);
    shader.setFloat(2, radius);              // uRadius
    shader.setFloat(3, rect.left);           // uOrigin
    shader.setFloat(4, rect.top);
    shader.setFloat(5, snapshot.origin.dx);  // uBgOrigin
    shader.setFloat(6, snapshot.origin.dy);
    shader.setFloat(7, snapshot.size.width); // uBgSize
    shader.setFloat(8, snapshot.size.height);
    shader.setFloat(9, refr);                // uRefract
    shader.setFloat(10, r);                  // uTint
    shader.setFloat(11, g);
    shader.setFloat(12, b);
    shader.setFloat(13, bev);                // uBevel
    shader.setFloat(14, falloff);            // uFalloff
    shader.setFloat(15, dispersion);         // uDispersion
    shader.setFloat(16, lightDir.dx);        // uLightDir
    shader.setFloat(17, lightDir.dy);
    shader.setFloat(18, saturation);         // uSaturation
    shader.setFloat(19, tintStrength);       // uTintStrength
    shader.setFloat(20, pressPos.dx);        // uPressPos
    shader.setFloat(21, pressPos.dy);
    shader.setFloat(22, press.clamp(-0.55, 1.30)); // uPress
    shader.setImageSampler(0, img);

    final paint = Paint()..shader = shader;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _RefractionPainter old) =>
      old.snapshot != snapshot ||
      old.radius != radius ||
      old.refract != refract ||
      old.bevel != bevel ||
      old.falloff != falloff ||
      old.dispersion != dispersion ||
      old.lightDir != lightDir ||
      old.saturation != saturation ||
      old.tintStrength != tintStrength ||
      old.tint != tint ||
      old.pressPos != pressPos ||
      old.press != press;
}
