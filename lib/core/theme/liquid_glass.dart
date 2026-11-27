import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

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
///
/// 交互（iOS 26 Liquid Glass 物理反馈）：
///   · 点击：圆角随按压增大（被指尖压扁）+ 弹簧缩小回弹 + 触点处的方向性光晕
///   · 长按：熔化加深、触点实时跟手、控件抬升 1.036× 并投下柔和阴影，
///     由上层弹出上下文菜单（见 GlassMenu）
///   · 全程配合 HapticFeedback（轻冲击 / 中冲击 / 选择刻度）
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

  // 长按三阶段：触发（传出卡片全局矩形）/ 跟手（全局触点）/ 抬手（全局触点）
  // 由调用方决定是否弹出 GlassMenu；物理反馈（熔化 + 抬升 + 触觉）在本控件内完成
  final void Function(Rect globalRect)? onLongPressStart;
  final void Function(Offset globalPos)? onLongPressMove;
  final void Function(Offset globalPos)? onLongPressEnd;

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
    this.onLongPressStart,
    this.onLongPressMove,
    this.onLongPressEnd,
  });

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press;

  /// 空间抬升：0..1.12，easeOutBack 会短暂过冲，形成弹簧弹出手感
  late final AnimationController _lift;
  final GlobalKey _glassKey = GlobalKey();
  Offset _pressPos = const Offset(-9999, -9999);
  bool _down = false;
  bool _longPress = false;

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
    _lift = AnimationController(
      vsync: this,
      lowerBound: 0,
      upperBound: 1.12,
      duration: const Duration(milliseconds: 240),
    );
  }

  @override
  void dispose() {
    _press.dispose();
    _lift.dispose();
    super.dispose();
  }

  /// 全局触点 → 玻璃局部坐标（Transform.scale 后的真实位置）
  Offset _toLocal(Offset global) {
    final ro = _glassKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) return ro.globalToLocal(global);
    return _pressPos;
  }

  Rect _globalRect() {
    final ro = _glassKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      return ro.localToGlobal(Offset.zero) & ro.size;
    }
    return Rect.zero;
  }

  void _onTapDown(TapDownDetails d) {
    _pressPos = _toLocal(d.globalPosition);
    if (!_down) setState(() => _down = true);
    HapticFeedback.lightImpact();
    _press.animateTo(1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic);
  }

  void _onTapEnd() {
    // 长按被识别后 Tap 也会被 reject，此时取消交给长按流程处理
    if (!_down || _longPress) return;
    setState(() => _down = false);
    _press.animateTo(0.0,
        duration: const Duration(milliseconds: 560),
        curve: Curves.elasticOut);
  }

  void _onLongPressStart(LongPressStartDetails d) {
    // Tap 的 cancel 可能比本回调早或晚一步到达，这里统一覆盖成熔化状态
    HapticFeedback.mediumImpact();
    setState(() {
      _down = true;
      _longPress = true;
      _pressPos = _toLocal(d.globalPosition);
    });
    _press.animateTo(0.95,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic);
    _lift.animateTo(1.0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutBack);
    widget.onLongPressStart?.call(_globalRect());
  }

  void _onLongPressMove(LongPressMoveUpdateDetails d) {
    // 跟手熔化：下陷中心实时追着指尖走，玻璃像是被拉成水滴
    setState(() => _pressPos = _toLocal(d.globalPosition));
    widget.onLongPressMove?.call(d.globalPosition);
  }

  void _onLongPressEnd(LongPressEndDetails d) {
    // 先按当前指尖位置结算菜单（划过即选中），再收回抬升 / 凝胶
    widget.onLongPressEnd?.call(d.globalPosition);
    if (!_longPress) return;
    setState(() {
      _longPress = false;
      _down = false;
    });
    _lift.animateTo(0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic);
    _press.animateTo(0.0,
        duration: const Duration(milliseconds: 560),
        curve: Curves.elasticOut);
  }

  /// 组装玻璃本体。必须在 AnimatedBuilder 内调用，
  /// 否则按压时拿到的还是上一帧的 _press.value / _pressPos。
  Widget _buildGlass() {
    // 点击时圆角随按压力度增大 → 像被指尖压扁；回弹过冲时钳到 0 不反向变尖
    final squeeze = _press.value.clamp(0.0, 1.0);
    final radius = widget.radius + 6.0 * squeeze;
    final borderRadius = BorderRadius.circular(radius);
    final lift = _lift.value;
    // 折射模式下玻璃本体自己会做染色 + 饱和度，白色洗底要大幅下调，
    // 否则奶白盖住折射，看起来就是一块磨砂塑料而不是玻璃。
    final bodyTint = widget.refract ? widget.tint * 0.35 : widget.tint;

    Widget glass = ClipRRect(
      key: _glassKey,
      borderRadius: borderRadius,
      child: RepaintBoundary(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: widget.blur, sigmaY: widget.blur),
          child: Stack(
            children: [
              // 真实背景折射（采样离屏背景纹理）
              if (widget.refract)
                Positioned.fill(
                  child: IgnorePointer(
                    // RepaintBoundary 隔离：按压逐帧重绘折射层时，
                    // 不再把 BackdropFilter 的模糊层标脏（否则每帧重算整块模糊）
                    child: RepaintBoundary(
                      child: BackgroundRefractionLayer(
                        radius: radius,
                        pressPos: _pressPos,
                        press: _press.value,
                      ),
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
                    painter: _SpecularBorderPainter(radius: radius),
                  ),
                ),
              ),
              // 程序化高光着色器（折射模式下由折射着色器自带高光，避免叠加过亮）
              if (!widget.refract)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: GlassShaderOverlay(
                        radius: radius,
                        pressPos: _pressPos,
                        press: _press.value,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (widget.shadow) {
      // 长按抬升时阴影同步放大、下移、加深，制造「浮起」的空间层次
      glass = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35 + 0.18 * lift),
              blurRadius: 30 + 26 * lift,
              offset: Offset(0, 14 + 10 * lift),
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
    final longPress = widget.onLongPressStart != null ||
        widget.onLongPressMove != null ||
        widget.onLongPressEnd != null;
    // 不可交互的玻璃没有按压状态，直接返回，不挂任何监听
    if (widget.onTap == null && !longPress) return _buildGlass();

    // 只在按压 / 抬升动画期间逐帧重建；静止时两个控制器都不动 → 零重绘
    return AnimatedBuilder(
      animation: Listenable.merge([_press, _lift]),
      builder: (context, _) {
        // 点击用弹簧缩小（松手时 press 可短暂为负 → 表面鼓一下再落回）；
        // 长按抬升系数 0.061 抵消仍在的挤压，净效果≈1.036×
        final scale = (1.0 - 0.025 * _press.value.clamp(-0.55, 1.0)) *
            (1.0 + 0.061 * _lift.value);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _onTapDown,
          onTapUp: (_) => _onTapEnd(),
          onTapCancel: _onTapEnd,
          onTap: widget.onTap,
          onLongPressStart: longPress ? _onLongPressStart : null,
          onLongPressMoveUpdate: longPress ? _onLongPressMove : null,
          onLongPressEnd: longPress ? _onLongPressEnd : null,
          child: Transform.scale(scale: scale, child: _buildGlass()),
        );
      },
    );
  }
}

/// ─────────────────────────────────────────────────────────────
/// 卡片样式控件：普通半透明卡片，无模糊、无折射、无液态物理。
///
/// 液态玻璃（LiquidGlass 及其按压动效）只保留给三处：
///   · 主界面右上角（计数徽章 / 设置按钮）
///   · 主界面右下角（新建悬浮按钮）
///   · 设置界面左上角（返回按钮）
/// 其余界面元素一律使用本卡片样式。
///
/// blur / tint / refract / shadow 为兼容 LiquidGlass 的旧参数，
/// 卡片样式下不产生模糊或折射效果（仅 tint 参与填充不透明度）。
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
    final border = dark ? Colors.white.withOpacity(0.14) : AppTheme.ink.withOpacity(0.10);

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
      onLongPressMoveUpdate:
          onLongPressMove == null ? null : (d) => onLongPressMove!(d.globalPosition),
      onLongPressEnd:
          onLongPressEnd == null ? null : (d) => onLongPressEnd!(d.globalPosition),
      child: card,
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
  final bool dark;
  const _BackdropDetailPainter({this.dark = true});

  @override
  void paint(Canvas canvas, Size size) {
    // 极淡、稀疏的点阵：只为给折射提供可咬合的高频内容。
    // 太密太亮会显得「花哨」，也会在玻璃里看出噪点。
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
    // 一次 drawPoints，避免上千次 drawCircle
    canvas.drawPoints(ui.PointMode.points, points, dot);
  }

  @override
  bool shouldRepaint(covariant _BackdropDetailPainter old) => old.dark != dark;
}

/// 静态极简背景：干净的深空渐变 + 极淡高频点阵 + 暗角。
///
/// **完全静态、零常驻动画** —— 这是保证 120fps 的关键：
///   * 原先有 3 团漂移光晕（18s `repeat()` 动画）+ 800ms 定时离屏捕获，
///     idle 时也在每帧重绘整屏、反复分配 GPU 纹理；
///   * 现在背景只在首帧（或尺寸变化）渲染一次、捕获一次，
///     之后没有任何东西周期性触发重绘 → 空闲时 GPU 负载为 0，
///     帧预算全部留给用户真正触发的按压动画。
///   * 光晕全部去掉（这是「花哨」的主因）；折射仍然可见——
///     极淡点阵提供高频内容供边缘压缩环咬合，暗角提供纵深。
class GlassBackground extends StatefulWidget {
  final Widget child;
  const GlassBackground({super.key, required this.child});

  @override
  State<GlassBackground> createState() => _GlassBackgroundState();
}

class _GlassBackgroundState extends State<GlassBackground>
    with WidgetsBindingObserver {
  final GlobalKey _bgKey = GlobalKey();
  late final ValueNotifier<BackgroundSnapshot> _snapshot;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _snapshot = ValueNotifier(const BackgroundSnapshot());
    WidgetsBinding.instance.addPostFrameCallback((_) => _captureWithRetry());
  }

  @override
  void didChangeMetrics() {
    // 旋转 / 分屏导致尺寸变化时重新捕获一次
    WidgetsBinding.instance.addPostFrameCallback((_) => _captureWithRetry());
  }

  /// 背景静态，正常只需捕获一次；失败才退避重试（首帧图层可能还没就绪）
  Future<void> _captureWithRetry() async {
    for (var i = 0; i < 6; i++) {
      if (await _capture()) return;
      await Future<void>.delayed(Duration(milliseconds: 80 * (i + 1)));
    }
  }

  Future<bool> _capture() async {
    if (_capturing) return false;
    final ctx = _bgKey.currentContext;
    if (ctx == null) return false;
    final ro = ctx.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) {
      return false;
    }
    _capturing = true;
    try {
      final origin = ro.localToGlobal(Offset.zero);
      final size = ro.size;
      final img = await ro.toImage(pixelRatio: 1.0);
      final old = _snapshot.value.image;
      _snapshot.value =
          BackgroundSnapshot(image: img, origin: origin, size: size);
      old?.dispose();
      return true;
    } catch (_) {
      return false; // 图层未就绪，由调用方退避重试
    } finally {
      _capturing = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _snapshot.value.image?.dispose();
    _snapshot.dispose();
    super.dispose();
  }

  /// 静态背景层：干净渐变 + 极淡点阵 + 暗角（深浅色自适应）。
  /// 只渲染一次，无任何常驻动画。
  Widget get _bgLayer {
    final dark = context.isDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: dark
            ? AppTheme.backgroundGradient
            : AppTheme.backgroundGradientLight,
      ),
      child: Stack(
        children: [
          // 高频细节（供折射采样；纯渐变看不出边缘压缩环）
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefractionScope(
      notifier: _snapshot,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 静态背景：只光栅化一次；RepaintBoundary 供一次性离屏捕获
          RepaintBoundary(key: _bgKey, child: _bgLayer),
          widget.child,
        ],
      ),
    );
  }
}
