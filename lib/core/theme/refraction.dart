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
/// 三通道色散、vibrancy 饱和度、有色介质染色与法线点光双瓣高光。
///
/// 低功耗：时间 uniform 量化到 30fps，参数不变时 `shouldRepaint=false`
/// 不触发 GPU 重绘；App 退到后台时暂停动画（与 Android 侧常驻通知服务无关）。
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
  });

  @override
  State<BackgroundRefractionLayer> createState() =>
      _BackgroundRefractionLayerState();
}

class _BackgroundRefractionLayerState extends State<BackgroundRefractionLayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _key = GlobalKey();
  late final AnimationController _time;
  final ui.FragmentShader? _shader =
      LiquidGlassShader.createRefractionShader();
  Rect? _globalRect;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _time = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _time.addListener(_measure);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 后台不跑装饰动画：省电，回前台自动恢复
    if (state == AppLifecycleState.resumed) {
      if (!_time.isAnimating) _time.repeat();
    } else if (_time.isAnimating) {
      _time.stop();
    }
  }

  void _measure() {
    final ro = _key.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      _globalRect = ro.localToGlobal(Offset.zero) & ro.size;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    return AnimatedBuilder(
      animation: _time,
      builder: (context, _) {
        // 量化到 ~30fps：值不变时 painter 参数相同 → shouldRepaint=false，
        // CustomPaint 复用上一帧 picture，静止时零 GPU 重绘
        final q = (_time.value * 12.0 * 30).floor() / 30.0;
        return CustomPaint(
          key: _key,
          size: Size.infinite,
          painter: _RefractionPainter(
            shader: shader,
            time: q,
            radius: widget.radius,
            refract: widget.refractStrength,
            bevel: widget.bevel,
            falloff: widget.falloff,
            dispersion: widget.dispersion,
            lightDir: widget.lightDir,
            saturation: widget.saturation,
            tintStrength: widget.tintStrength,
            tint: widget.tint,
            snapshot: snapshot,
            rectGetter: () => _globalRect,
          ),
        );
      },
    );
  }
}

class _RefractionPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final double time;
  final double radius;
  final double refract;
  final double bevel;
  final double falloff;
  final double dispersion;
  final Offset lightDir;
  final double saturation;
  final double tintStrength;
  final Color tint;
  final BackgroundSnapshot snapshot;
  final Rect? Function() rectGetter;

  _RefractionPainter({
    required this.shader,
    required this.time,
    required this.radius,
    required this.refract,
    required this.bevel,
    required this.falloff,
    required this.dispersion,
    required this.lightDir,
    required this.saturation,
    required this.tintStrength,
    required this.tint,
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
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, radius);
    shader.setFloat(3, rect.left);
    shader.setFloat(4, rect.top);
    shader.setFloat(5, snapshot.origin.dx);
    shader.setFloat(6, snapshot.origin.dy);
    shader.setFloat(7, snapshot.size.width);
    shader.setFloat(8, snapshot.size.height);
    shader.setFloat(9, refr);
    shader.setFloat(10, r);
    shader.setFloat(11, g);
    shader.setFloat(12, b);
    shader.setFloat(13, time);
    shader.setFloat(14, bev);
    shader.setFloat(15, falloff);
    shader.setFloat(16, dispersion);
    shader.setFloat(17, lightDir.dx);
    shader.setFloat(18, lightDir.dy);
    shader.setFloat(19, saturation);
    shader.setFloat(20, tintStrength);
    shader.setImageSampler(0, img);

    final paint = Paint()..shader = shader;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _RefractionPainter old) =>
      old.time != time ||
      old.snapshot != snapshot ||
      old.radius != radius ||
      old.refract != refract ||
      old.bevel != bevel ||
      old.falloff != falloff ||
      old.dispersion != dispersion ||
      old.lightDir != lightDir ||
      old.saturation != saturation ||
      old.tintStrength != tintStrength ||
      old.tint != tint;
}
