import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/app_settings.dart';
import '../../../core/theme/glass_menu.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/theme/priority_style.dart';
import '../../../data/models/schedule_item.dart';
import '../../../core/theme/app_theme.dart';
import 'swipe_actions.dart';

/// 单条日程的卡片（右滑完成 / 左滑删除，完成时弹簧回弹）
class ScheduleCard extends StatefulWidget {
  final ScheduleItem item;
  final VoidCallback? onTap;
  final VoidCallback? onCopy;
  final VoidCallback? onDelete;

  /// 右滑切换完成状态
  final VoidCallback? onToggleDone;

  /// 长按菜单里快速调整优先级
  final ValueChanged<SchedulePriority>? onSetPriority;

  ScheduleCard({
    super.key,
    required this.item,
    this.onTap,
    this.onCopy,
    this.onDelete,
    this.onToggleDone,
    this.onSetPriority,
  });

  @override
  State<ScheduleCard> createState() => _ScheduleCardState();
}

class _ScheduleCardState extends State<ScheduleCard>
    with SingleTickerProviderStateMixin {
  /// 完成状态切换时的弹簧回弹（elasticOut 会轻微过冲再落回）
  late final AnimationController _pop;
  late final Animation<double> _scale;

  ScheduleItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
      value: 1.0,
    );
    _scale = Tween<double>(begin: 0.93, end: 1.0).animate(
      CurvedAnimation(parent: _pop, curve: Curves.elasticOut),
    );
  }

  @override
  void didUpdateWidget(covariant ScheduleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.completed != widget.item.completed) {
      _pop.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  /// 左侧图标颜色 = 优先级（紧急红 / 中等黄 / 一般蓝）
  Color get _accent => PriorityStyle.colorOf(item.priority);

  @override
  Widget build(BuildContext context) {
    final timeText = item.startTime == null
        ? '时间待定'
        : DateFormat('MM月dd日 HH:mm').format(item.startTime!);

    // 长按菜单项（用对象身份结算，避免重名标签误判）
    final openItem = GlassMenuItem(
        icon: Icons.open_in_new_rounded,
        label: '查看详情',
        onTap: () => widget.onTap?.call());
    final urgentItem = GlassMenuItem(
        icon: Icons.priority_high_rounded,
        label: '设为紧急',
        onTap: () => widget.onSetPriority?.call(SchedulePriority.high));
    final mediumItem = GlassMenuItem(
        icon: Icons.remove_rounded,
        label: '设为中等',
        onTap: () => widget.onSetPriority?.call(SchedulePriority.medium));
    final normalItem = GlassMenuItem(
        icon: Icons.low_priority_rounded,
        label: '设为一般',
        onTap: () => widget.onSetPriority?.call(SchedulePriority.low));
    final copyItem = GlassMenuItem(
        icon: Icons.copy_all_rounded,
        label: '复制原文',
        onTap: () => widget.onCopy?.call());
    final deleteItem = GlassMenuItem(
        icon: Icons.delete_outline_rounded,
        label: '删除',
        destructive: true,
        onTap: () => widget.onDelete?.call());

    // RepaintBoundary：列表滚动时平移已光栅化的卡片，不再整卡重绘
    return RepaintBoundary(
      child: SwipeActions(
        completed: item.completed,
        // 设置页「滑动操作」可对调两侧动作（AppSettings 变更会重建主页列表）
        swapSides: AppSettings.instance.swipeSwap,
        onTap: widget.onTap,
        onToggleDone: widget.onToggleDone,
        onDelete: widget.onDelete,
        barBottomInset: 14,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: ScaleTransition(
            scale: _scale,
            child: GlassCard(
              refract: true,
              blur: 12,
              padding: const EdgeInsets.all(16),
              onLongPressStart: (rect) => GlassMenu.show(
                context,
                anchor: rect,
                items: [
                  openItem,
                  if (widget.onSetPriority != null) ...[
                    urgentItem,
                    mediumItem,
                    normalItem,
                  ],
                  if (widget.onCopy != null) copyItem,
                  if (widget.onDelete != null) deleteItem,
                ],
              ),
              onLongPressMove: (pos) => GlassMenu.hoverAt(pos),
              onLongPressEnd: (pos) {
                final picked = GlassMenu.finish(pos);
                if (picked == null) return;
                if (picked == openItem) widget.onTap?.call();
                if (picked == urgentItem) {
                  widget.onSetPriority?.call(SchedulePriority.high);
                }
                if (picked == mediumItem) {
                  widget.onSetPriority?.call(SchedulePriority.medium);
                }
                if (picked == normalItem) {
                  widget.onSetPriority?.call(SchedulePriority.low);
                }
                if (picked == copyItem) widget.onCopy?.call();
                if (picked == deleteItem) widget.onDelete?.call();
              },
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 左侧色条 + 图标（已完成变灰勾）
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: item.completed
                          ? context.fg(0.10)
                          : _accent.withOpacity(0.22),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: item.completed
                              ? context.fg(0.20)
                              : _accent.withOpacity(0.5)),
                    ),
                    child: Icon(
                        item.completed
                            ? Icons.check_rounded
                            : Icons.event_available_rounded,
                        color: item.completed ? context.fg(0.55) : _accent,
                        size: 22),
                  ),
                  SizedBox(width: 14),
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
                            color: item.completed
                                ? context.fg(0.45)
                                : context.fg(1),
                            height: 1.25,
                            decoration: item.completed
                                ? TextDecoration.lineThrough
                                : TextDecoration.none,
                          ),
                        ),
                        SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.schedule_rounded,
                                size: 14, color: context.fg(0.7)),
                            SizedBox(width: 4),
                            Text(timeText,
                                style: TextStyle(
                                    fontSize: 12.5,
                                    color: context.fg(0.75))),
                          ],
                        ),
                        if (item.location != null &&
                            item.location!.isNotEmpty) ...[
                          SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(Icons.place_outlined,
                                  size: 14, color: context.fg(0.7)),
                              SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  item.location!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: context.fg(0.75)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: 8),
                  // 来源 app 小标签
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: context.fg(0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.sourceApp,
                      style: TextStyle(fontSize: 10.5, color: context.fg(0.8)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
