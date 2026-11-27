import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'app_theme.dart';
import 'glass_shader.dart';
import 'refraction.dart';

/// ─────────────────────────────────────────────────────────────
/// 液态玻璃卡片（iOS 26 "Liquid Glass" 风格）
///
/// 组成：
///   1. 背景模糊（BackdropFilter + ImageFilter.blur）—— 透出下层色彩
///   2. [refract=true] 真实背景折射层（离屏采样 + 法线偏移 UV，见 glass_refraction.frag）
///   3. 半透明渐变玻璃着色（顶部更亮）
///   4. 高光描边 + 程序化高光着色器（非折射模式）
///   5. 柔和投影
///
/// 按压凝胶：按下时以触点为中心让玻璃「下陷」，折射随之推移、
/// 下陷边缘聚一圈光；松手用 elasticOut 回弹（允许短暂过冲为负值，
/// 表面向外鼓一下再落回）。玻璃体本身不再有波浪光带动画。
/// ─────────────────────────────────────────────────────────────
class LiquidGlass extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final double tint;
  final bool shadow;
  final bool refract; // 是否启用真实背景折射
  final VoidCallback? onTap;

  const LiquidGlass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.blur = 22,
    this.tint = 0.18,
    this.shadow = true,
    this.refract = false,
    this.onTap,
  });

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press;
  final GlobalKey _glassKey = GlobalKey();
  Offset _pressPos = const Offset(-9999, -9999);
  bool _down = false;

  @override
  void initState() {
    super.initState();
    // 允许回弹到负值：松手后表面先向外鼓一下再落回（凝胶感）
    _press = AnimationController(
      vsync: this,
      lowerBound: -0.55,
      upperBound: 1.30,
      duration: const Duration(milliseconds: 120),
    );
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails d) {
    final ro = _glassKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      _pressPos = ro.globalToLocal(d.globalPosition);
    }
    if (!_down) setState(() => _down = true);
    _press.animateTo(1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic);
  }

  void _onTapEnd() {
    if (!_down) return;
    setState(() => _down = false);
    _press.animateTo(0.0,
        duration: const Duration(milliseconds: 560),
        curve: Curves.elasticOut);
  }

  /// 组装玻璃本体。必须在 AnimatedBuilder 内调用，
  /// 否则按压时拿到的还是上一帧的 _press.value / _pressPos。
  Widget _buildGlass() {
    final borderRadius = BorderRadius.circular(widget.radius);
    // 折射模式下玻璃本体自己会做染色 + 饱和度，白色洗底要大幅下调，
    // 否则奶白盖住折射，看起来就是一块磨砂塑料而不是玻璃。
    final bodyTint = widget.refract ? widget.tint * 0.35 : widget.tint;

    Widget glass = ClipRRect(
      key: _glassKey,
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
        child: Stack(
          children: [
            // 真实背景折射（采样离屏背景纹理）
            if (widget.refract)
              Positioned.fill(
                child: IgnorePointer(
                  child: BackgroundRefractionLayer(
                    radius: widget.radius,
                    pressPos: _pressPos,
                    press: _press.value,
                  ),
                ),
              ),
            // 玻璃着色
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withOpacity(bodyTint),
                      Colors.white.withOpacity(bodyTint * 0.22),
                    ],
                  ),
                ),
              ),
            ),
            // 内容
            Padding(padding: widget.padding, child: widget.child),
            // 高光描边
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _SpecularBorderPainter(radius: widget.radius),
                ),
              ),
            ),
            // 程序化高光着色器（折射模式下由折射着色器自带高光，避免叠加过亮）
            if (!widget.refract)
              Positioned.fill(
                child: IgnorePointer(
                  child: GlassShaderOverlay(
                    radius: widget.radius,
                    pressPos: _pressPos,
                    press: _press.value,
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (widget.shadow) {
      glass = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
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
    return glass;
  }

  @override
  Widget build(BuildContext context) {
    // 不可交互的玻璃没有按压状态，直接返回，不挂任何监听
    if (widget.onTap == null) return _buildGlass();

    // 按压期间才逐帧重建（凝胶形变）；静止时控制器不变 → 零重建
    return AnimatedBuilder(
      animation: _press,
      builder: (context, _) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _onTapDown,
          onTapUp: (_) => _onTapEnd(),
          onTapCancel: _onTapEnd,
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? 0.985 : 1.0,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: _buildGlass(),
          ),
        );
      },
    );
  }
}

/// 高光描边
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
          Color(0xD9FFFFFF),
          Color(0x14FFFFFF),
          Color(0x66FFFFFF),
        ],
        stops: [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _SpecularBorderPainter oldDelegate) =>
      oldDelegate.radius != radius;
}

/// 背景高频细节：极淡的点阵 / 细线。
/// 折射与色散只在高频内容上可见，纯渐变背景看不出边缘压缩环；
/// 这层几乎不改变观感，但给折射着色器提供了可采样的纹理。
class _BackdropDetailPainter extends CustomPainter {
  const _BackdropDetailPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const step = 26.0;
    final points = <Offset>[];
    for (double y = 12; y < size.height; y += step) {
      for (double x = 12; x < size.width; x += step) {
        points.add(Offset(x, y));
      }
    }
    final dot = Paint()
      ..color = const Color(0x0DFFFFFF)
      ..strokeWidth = 2.2
      ..strokeCap = ui.StrokeCap.round;
    // 一次 drawPoints，避免上千次 drawCircle
    canvas.drawPoints(ui.PointMode.points, points, dot);
    final line = Paint()
      ..color = const Color(0x08FFFFFF)
      ..strokeWidth = 0.6;
    for (double y = 12; y < size.height; y += step * 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropDetailPainter old) => false;
}

/// 动态渐变背景：离屏捕获为纹理供折射采样 + 几团缓慢漂移的光晕 + 暗角
///
/// 内存 / 功耗要点：
///   * 光晕用 RadialGradient 直接画，**不再用 ImageFiltered 高斯模糊**——
///     后者每帧要开一个 saveLayer（3 团≈ 10+MB 图层纹理）并跑 3 次大半径
///     卷积；径向渐变是一次普通填充，零图层、零卷积，观感等价。
///   * 背景动画量化到 ~30fps；退后台停动画、停离屏捕获。
///   * 离屏捕获 800ms 一次（原 500ms），带防重入，避免 GPU 回读叠加。
class GlassBackground extends StatefulWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  State<GlassBackground> createState() => _GlassBackgroundState();
}

class _GlassBackgroundState extends State<GlassBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  final GlobalKey _bgKey = GlobalKey();
  late final ValueNotifier<BackgroundSnapshot> _snapshot;
  Timer? _captureTimer;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _snapshot = ValueNotifier(const BackgroundSnapshot());
    _controller =
        AnimationController(vsync: this, duration: const Duration(seconds: 18))
          ..repeat();
    _startCapture();
    WidgetsBinding.instance.addPostFrameCallback((_) => _capture());
  }

  void _startCapture() {
    _captureTimer?.cancel();
    // 背景漂移极慢（18s 一圈），800ms 足够；后台由生命周期完全停掉
    _captureTimer = Timer.periodic(const Duration(milliseconds: 800), (_) {
      if (!_capturing) _capture();
    });
  }

  void _stopCapture() => _captureTimer?.cancel();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_controller.isAnimating) _controller.repeat();
      _startCapture();
      _capture();
    } else {
      if (_controller.isAnimating) _controller.stop();
      _stopCapture();
    }
  }

  Future<void> _capture() async {
    if (_capturing) return;
    final ctx = _bgKey.currentContext;
    if (ctx == null) return;
    final ro = ctx.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return;
    _capturing = true;
    try {
      final origin = ro.localToGlobal(Offset.zero);
      final size = ro.size;
      final img = await ro.toImage(pixelRatio: 1.0);
      final old = _snapshot.value.image;
      _snapshot.value =
          BackgroundSnapshot(image: img, origin: origin, size: size);
      old?.dispose();
    } catch (_) {
      // 忽略捕获失败（自愈，下个周期重试）
    } finally {
      _capturing = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopCapture();
    _snapshot.value.image?.dispose();
    _snapshot.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 柔和光晕：径向渐变直接填充，不创建 saveLayer、不做高斯卷积。
  /// 停点取自高斯衰减的大致形状（1 → 0.55 → 0.18 → 0）。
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
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withOpacity(opacity),
              color.withOpacity(opacity * 0.55),
              color.withOpacity(opacity * 0.18),
              color.withOpacity(0),
            ],
            stops: const [0.0, 0.42, 0.72, 1.0],
          ),
        ),
      ),
    );
  }

  Widget _bgLayer(double t) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: AppTheme.backgroundGradient),
      child: Stack(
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
          // 高频细节（供折射采样）
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: const _BackdropDetailPainter()),
            ),
          ),
          // 暗角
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefractionScope(
      notifier: _snapshot,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          // 量化到 ~30fps：同一档内 widget 树不变，不重新光栅化
          final q = (_controller.value * 18.0 * 30).floor() / (18.0 * 30);
          final t = q * 2 * math.pi;
          return Stack(
            fit: StackFit.expand,
            children: [
              // 仅背景层离屏捕获（不含页面内容，避免折射自身）
              RepaintBoundary(key: _bgKey, child: _bgLayer(t)),
              if (child != null) child,
            ],
          );
        },
        child: widget.child,
      ),
    );
  }
}
