import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_theme.dart';
import 'press_scale.dart';

/// 按住确认的一键清空胶囊按钮（日志页「清空」与回收站「清空」共用）。
///
/// · 按住：外圈进度环顺时针走满（默认 1.5s），按钮本身按住弹性放大；
/// · 中途松手：进度环倒退归零，不执行；
/// · 走满：震动一次，按钮左右轻震并变为「对勾 + 已删除」，2.4s 后恢复原状
///   （[onCleared] 照常已触发，由调用方负责真正清空）；
/// · 只做视觉反馈，不弹 SnackBar——列表 / 计数刷新就是反馈。
class HoldToClearPill extends StatefulWidget {
  /// 按住走满后触发，调用方负责清空数据 / 刷新列表
  final VoidCallback onCleared;

  /// 常态文案（默认「清空」）
  final String label;

  /// 常态图标
  final IconData icon;

  /// 走满后的完成文案
  final String doneLabel;

  /// 按住多久算确认
  final Duration holdDuration;

  const HoldToClearPill({
    super.key,
    required this.onCleared,
    this.label = '清空',
    this.icon = Icons.delete_sweep_outlined,
    this.doneLabel = '已删除',
    this.holdDuration = const Duration(milliseconds: 1500),
  });

  @override
  State<HoldToClearPill> createState() => _HoldToClearPillState();
}

class _HoldToClearPillState extends State<HoldToClearPill>
    with TickerProviderStateMixin {
  late final AnimationController _progress;
  late final AnimationController _shake;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: widget.holdDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _onHoldComplete();
      });
    _shake = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
  }

  @override
  void dispose() {
    _progress.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _onHoldComplete() {
    if (_done) return;
    HapticFeedback.mediumImpact();
    _shake.forward(from: 0);
    setState(() => _done = true);
    widget.onCleared();
    Future.delayed(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      setState(() => _done = false);
      _progress.value = 0;
    });
  }

  void _startHold() {
    if (_done) return;
    HapticFeedback.selectionClick();
    _progress.forward(from: _progress.value);
  }

  void _cancelHold() {
    if (_done) return;
    // 中途松手：进度环倒退归零
    _progress.animateBack(
      0,
      duration: Duration(milliseconds: 120 + (_progress.value * 420).round()),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = context.fg(0.85);
    // 按住弹性放大 1.3 倍，松手弹性恢复
    return PressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _startHold(),
        onTapUp: (_) => _cancelHold(),
        onTapCancel: _cancelHold,
        child: AnimatedBuilder(
          animation: Listenable.merge([_progress, _shake]),
          builder: (context, _) {
            // 走满后的左右轻震（衰减正弦）
            final st = _shake.value;
            final dx = st == 0 || st == 1
                ? 0.0
                : math.sin(st * math.pi * 6) * 3.2 * (1 - st);

            final ringColor = _done ? _doneColor : _activeColor;

            return Transform.translate(
              offset: Offset(dx, 0),
              child: CustomPaint(
                foregroundPainter: _RingPainter(
                  progress: _progress.value,
                  color: ringColor,
                  radius: 16,
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _done
                        ? _doneColor.withOpacity(0.14)
                        : context.fg(0.06),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: _done
                            ? _doneColor.withOpacity(0.55)
                            : context.fg(0.12)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: _done
                        ? [
                            Icon(Icons.check_rounded, size: 15, color: _doneColor),
                            SizedBox(width: 5),
                            Text(widget.doneLabel,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: _doneColor)),
                          ]
                        : [
                            Icon(widget.icon, size: 15, color: fg),
                            SizedBox(width: 5),
                            Text(widget.label,
                                style: TextStyle(fontSize: 13, color: fg)),
                          ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

const Color _activeColor = Color(0xFFFF6B6B);
const Color _doneColor = Color(0xFF00C2A8);

/// 沿按钮圆角矩形外圈从顶部顺时针绘制的进度环
class _RingPainter extends CustomPainter {
  final double progress; // 0..1
  final Color color;
  final double radius;

  _RingPainter(
      {required this.progress, required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final rect = (Offset.zero & size).deflate(1.0);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final path = Path()..addRRect(rrect);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = color;

    if (progress >= 1.0) {
      canvas.drawPath(path, paint);
      return;
    }
    // 从 path 起点（左上角）开始顺时针画到 progress 位置
    final metric = path.computeMetrics().first;
    final drawLen = metric.length * progress;
    canvas.drawPath(metric.extractPath(0, drawLen), paint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress || old.color != color;
}
