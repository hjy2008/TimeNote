import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../data/models/schedule_item.dart';

/// 「最近」置顶区：置顶日程切换时做过渡动画。
///
/// - 切换：新卡片从上方轻轻落下 + 淡入放大，旧卡片淡出收缩（AnimatedSwitcher）
/// - 卡片高度不同时用 AnimatedSize 平滑过渡，避免列表跳动
/// - 「最近」图标做一次放大脉冲、文字闪一下高亮，提示「置顶换人了」
class PinnedSection extends StatefulWidget {
  final ScheduleItem item;
  final Widget card;

  const PinnedSection({super.key, required this.item, required this.card});

  @override
  State<PinnedSection> createState() => _PinnedSectionState();
}

class _PinnedSectionState extends State<PinnedSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  static const Color _accent = Color(0xFF0A84FF);

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 620));
  }

  @override
  void didUpdateWidget(covariant PinnedSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _pulse.forward(from: 0); // 置顶换人：来一次脉冲
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) {
            // sin 波形 0 → 1 → 0：一次轻快的「眨眼」脉冲
            final wave = math.sin(math.pi * _pulse.value).clamp(0.0, 1.0);
            return Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
              child: Row(
                children: [
                  Transform.scale(
                    scale: 1 + 0.42 * wave,
                    child: Icon(Icons.bolt_rounded, size: 15, color: _accent),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '最近',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color.lerp(_accent, Colors.white, 0.45 * wave),
                      shadows: wave > 0.01
                          ? [
                              Shadow(
                                color: _accent.withOpacity(0.65 * wave),
                                blurRadius: 12,
                              ),
                            ]
                          : null,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            key: const ValueKey('pinned-switcher'),
            duration: const Duration(milliseconds: 360),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              final curved = CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              );
              // 出场的旧卡片：淡出 + 轻微收缩
              if (animation.status == AnimationStatus.reverse) {
                return FadeTransition(
                  opacity: CurvedAnimation(
                      parent: animation, curve: Curves.easeIn),
                  child: ScaleTransition(
                    scale:
                        Tween<double>(begin: 1.0, end: 0.94).animate(curved),
                    child: child,
                  ),
                );
              }
              // 入场的新卡片：从上方 12px 落下 + 淡入放大
              return FadeTransition(
                opacity: curved,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.08),
                    end: Offset.zero,
                  ).animate(curved),
                  child: ScaleTransition(
                    scale:
                        Tween<double>(begin: 0.95, end: 1.0).animate(curved),
                    child: child,
                  ),
                ),
              );
            },
            child: widget.card,
          ),
        ),
      ],
    );
  }
}
