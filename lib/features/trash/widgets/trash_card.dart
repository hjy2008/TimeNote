import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../data/models/schedule_item.dart';

const _green = Color(0xFF34C759);
const _red = Color(0xFFFF3B30);

/// 回收站里的一条日程。
///
/// 交互（与主页日程卡片同一套视觉语言）：
/// · 左滑 / 右滑 → 恢复这条日程（两侧都是绿色「恢复」操作条）；
/// · 长按按住 → 红色进度条走满（900ms）后**永久删除**，中途松手取消
///   （和日志页「清空」按钮的按住确认是同一类操作）。
class TrashCard extends StatefulWidget {
  final ScheduleItem item;

  /// 左右滑动 / 点按「恢复」触发
  final VoidCallback? onRestore;

  /// 长按按住走满后触发：从数据库永久删除
  final VoidCallback? onPurge;

  const TrashCard({
    super.key,
    required this.item,
    this.onRestore,
    this.onPurge,
  });

  @override
  State<TrashCard> createState() => _TrashCardState();
}

class _TrashCardState extends State<TrashCard>
    with TickerProviderStateMixin {
  /// 长按按住进度：走满 = 永久删除
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..addStatusListener(_onHoldStatus);

  /// 按住时的轻微放大（180ms easeOutBack，略微过冲后落定）
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  bool _holding = false;

  ScheduleItem get item => widget.item;

  void _onHoldStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    HapticFeedback.heavyImpact();
    widget.onPurge?.call();
  }

  void _startHold() {
    setState(() => _holding = true);
    HapticFeedback.selectionClick();
    _hold.forward(from: 0);
    _press.forward(from: 0);
  }

  void _cancelHold() {
    if (!_holding) return;
    setState(() => _holding = false);
    _hold.animateBack(
      0,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
    );
    _press.animateBack(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _hold.dispose();
    _press.dispose();
    super.dispose();
  }

  String get _deletedAtLabel {
    final t = item.deletedAt;
    if (t == null) return '在回收站';
    final now = DateTime.now();
    final sameDay = t.year == now.year &&
        t.month == now.month &&
        t.day == now.day;
    return sameDay
        ? '删除于今天 ${DateFormat('HH:mm').format(t)}'
        : '删除于 ${DateFormat('M月d日 HH:mm').format(t)}';
  }

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('trash-${item.id}'),
      direction: DismissDirection.horizontal,
      background: _restoreBar(context, alignLeft: true),
      secondaryBackground: _restoreBar(context, alignLeft: false),
      onDismissed: (_) => widget.onRestore?.call(),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPressStart: (_) => _startHold(),
          onLongPressEnd: (_) => _cancelHold(),
          onLongPressCancel: _cancelHold,
          child: AnimatedBuilder(
            animation: _press,
            builder: (context, child) {
              // 按住时轻微放大（easeOutBack 过冲一点再落定），松手弹回原大小
              final t = Curves.easeOutBack.transform(_press.value);
              return Transform.scale(
                key: const ValueKey('trash-press-scale'),
                scale: 1.0 + 0.04 * t,
                child: child,
              );
            },
            child: GlassCard(
              radius: 24,
              blur: 12,
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _red.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _red.withOpacity(0.4)),
                        ),
                        child: Icon(
                          _holding
                              ? Icons.delete_forever_rounded
                              : Icons.delete_outline_rounded,
                          color: _red,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: context.fg(0.92),
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Icon(Icons.schedule_rounded,
                                    size: 14, color: context.fg(0.7)),
                                const SizedBox(width: 4),
                                Text(item.timeLabel,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        color: context.fg(0.75))),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(Icons.delete_sweep_outlined,
                                    size: 14, color: context.fg(0.55)),
                                const SizedBox(width: 4),
                                Text(_deletedAtLabel,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: context.fg(0.55))),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: context.fg(0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          item.sourceApp,
                          style: TextStyle(
                              fontSize: 10.5, color: context.fg(0.8)),
                        ),
                      ),
                    ],
                  ),
                  // 长按按住时的红色进度条 + 提示
                  AnimatedBuilder(
                    animation: _hold,
                    builder: (context, _) {
                      if (!_holding && _hold.value <= 0.001) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        children: [
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: _hold.value,
                              minHeight: 3,
                              color: _red,
                              backgroundColor: context.fg(0.08),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(
                                '继续按住永久删除，松手取消',
                                style: TextStyle(
                                    fontSize: 11, color: _red.withOpacity(0.9)),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 左右滑时露出的绿色「恢复」条
  Widget _restoreBar(BuildContext context, {required bool alignLeft}) {
    final icon = Icon(Icons.restore_rounded, size: 20, color: _green);
    final label = Text(
      '恢复',
      style: TextStyle(
          fontSize: 13, fontWeight: FontWeight.w600, color: _green),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        alignment: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          color: _green.withOpacity(0.16),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _green.withOpacity(0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: alignLeft
              ? [icon, const SizedBox(width: 8), label]
              : [label, const SizedBox(width: 8), icon],
        ),
      ),
    );
  }
}
