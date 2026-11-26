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

  bool get ready =>
      image != null && size.width > 0 && size.height > 0;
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

/// 真实背景折射层：采样离屏背景纹理，按圆角玻璃法线偏移 UV，实现边缘折射/放大。
/// 无快照（或着色器不可用）时绘制为空，自动回退到下方模糊玻璃。
class BackgroundRefractionLayer extends StatefulWidget {
  final double radius;
  final Color tint;
  final double refractStrength;

  const BackgroundRefractionLayer({
    super.key,
    required this.radius,
    this.tint = const Color(0xFFBFD0FF),
    this.refractStrength = 16,
  });

  @override
  State<BackgroundRefractionLayer> createState() =>
      _BackgroundRefractionLayerState();
}

class _BackgroundRefractionLayerState extends State<BackgroundRefractionLayer>
    with SingleTickerProviderStateMixin {
  final GlobalKey _key = GlobalKey();
  late final AnimationController _time;
  final ui.FragmentShader? _shader =
      LiquidGlassShader.createRefractionShader();
  Rect? _globalRect;

  @override
  void initState() {
    super.initState();
    _time = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _time.addListener(_measure);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final ro = _key.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      _globalRect = ro.localToGlobal(Offset.zero) & ro.size;
    }
  }

  @override
  void dispose() {
    _time.removeListener(_measure);
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return const SizedBox.shrink();
    final snapshot = RefractionScope.of(context);
    if (snapshot == null || !snapshot.ready) return const SizedBox.shrink();
    return CustomPaint(
      key: _key,
      size: Size.infinite,
      painter: _RefractionPainter(
        shader: shader,
        time: _time,
        radius: widget.radius,
        refract: widget.refractStrength,
        tint: widget.tint,
        snapshot: snapshot,
        rectGetter: () => _globalRect,
      ),
    );
  }
}

class _RefractionPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final Animation<double> time;
  final double radius;
  final double refract;
  final Color tint;
  final BackgroundSnapshot snapshot;
  final Rect? Function() rectGetter;

  _RefractionPainter({
    required this.shader,
    required this.time,
    required this.radius,
    required this.refract,
    required this.tint,
    required this.snapshot,
    required this.rectGetter,
  }) : super(repaint: time);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = rectGetter();
    final img = snapshot.image;
    if (rect == null || img == null || size.isEmpty) return;

    final argb = tint.value;
    final r = ((argb >> 16) & 0xFF) / 255.0;
    final g = ((argb >> 8) & 0xFF) / 255.0;
    final b = (argb & 0xFF) / 255.0;

    // 浮点槽位需与 glass_refraction.frag 严格一致
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, radius);
    shader.setFloat(3, rect.left);
    shader.setFloat(4, rect.top);
    shader.setFloat(5, snapshot.origin.dx);
    shader.setFloat(6, snapshot.origin.dy);
    shader.setFloat(7, snapshot.size.width);
    shader.setFloat(8, snapshot.size.height);
    shader.setFloat(9, refract);
    shader.setFloat(10, r);
    shader.setFloat(11, g);
    shader.setFloat(12, b);
    shader.setFloat(13, time.value * 12.0);
    shader.setImageSampler(0, img);

    final paint = Paint()..shader = shader;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _RefractionPainter old) => true;
}
