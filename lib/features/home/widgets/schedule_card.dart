import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/app_settings.dart';
import '../../../core/theme/glass_menu.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../data/models/schedule_item.dart';
import '../../../core/theme/app_theme.dart';

/// 单条日程的卡片（支持左滑/右滑操作，完成时弹簧回弹）
class ScheduleCard extends StatefulWidget {
  final ScheduleItem item;
  final VoidCallback? onTap;
  final VoidCallback? onCopy;
  final VoidCallback? onDelete;

  /// 标记 / 取消完成（滑动触发，方向由设置里的「对调方向」决定）
  final VoidCallback? onToggleDone;

  ScheduleCard({
    super.key,
    required this.item,
    this.onTap,
    this.onCopy,
    this.onDelete,
    this.onToggleDone,
  });

  @override
  State<ScheduleCard> createState() => _ScheduleCardState();
}

class _ScheduleCardState extends State<ScheduleCard>
    with SingleTickerProviderStateMixin {
  static const double _cardRadius = 24;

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

  Color get _accent {
    switch (item.priority) {
      case SchedulePriority.high:
        return Color(0xFFFF6B6B);
      case SchedulePriority.medium:
        return Color(0xFF0A84FF);
      case SchedulePriority.low:
        return Color(0xFF00C2A8);
    }
  }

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
    final copyItem = GlassMenuItem(
        icon: Icons.copy_all_rounded,
        label: '复制原文',
        onTap: () => widget.onCopy?.call());
    final deleteItem = GlassMenuItem(
        icon: Icons.delete_outline_rounded,
        label: '删除',
        destructive: true,
        onTap: () => widget.onDelete?.call());

    // 滑动方向：默认 左滑(向左) = 完成，右滑 = 删除；设置里可对调
    final swap = AppSettings.instance.swipeSwap;
    final leftDeletes = swap;
    final rightDeletes = !swap;

    Widget swipeBg({required bool deletes, required bool alignRight}) {
      final color = deletes ? const Color(0xFFFF6B6B) : const Color(0xFF00C2A8);
      final label = deletes
          ? '删除'
          : item.completed
              ? '取消完成'
              : '标记完成';
      final icon = deletes
          ? Icons.delete_outline_rounded
          : item.completed
              ? Icons.undo_rounded
              : Icons.check_rounded;
      return Container(
        alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
        padding: EdgeInsets.symmetric(horizontal: 26),
        decoration: BoxDecoration(
          color: color.withOpacity(context.isDark ? 0.24 : 0.15),
          borderRadius: BorderRadius.circular(_cardRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: color),
            SizedBox(width: 7),
            Text(label,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: color)),
          ],
        ),
      );
    }

    // RepaintBoundary：列表滚动时平移已光栅化的卡片，不再整卡重绘
    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.only(bottom: 14),
        child: ScaleTransition(
          scale: _scale,
          child: Dismissible(
            key: ValueKey('swipe-${item.id}'),
            // 右滑(startToEnd)：底色在左；左滑(endToStart)：底色在右
            background: swipeBg(deletes: rightDeletes, alignRight: false),
            secondaryBackground:
                swipeBg(deletes: leftDeletes, alignRight: true),
            // 完成：触发后卡片弹回（confirmDismiss 返回 false）；
            // 删除：直接移除（返回 true）
            confirmDismiss: (direction) async {
              final left = direction == DismissDirection.endToStart;
              if (left ? leftDeletes : rightDeletes) {
                HapticFeedback.mediumImpact();
                widget.onDelete?.call();
                return true;
              }
              HapticFeedback.mediumImpact();
              widget.onToggleDone?.call();
              return false;
            },
            child: GlassCard(
              onTap: widget.onTap,
              refract: true,
              blur: 12,
              padding: EdgeInsets.all(16),
              onLongPressStart: (rect) => GlassMenu.show(
                context,
                anchor: rect,
                items: [
                  openItem,
                  if (widget.onCopy != null) copyItem,
                  if (widget.onDelete != null) deleteItem,
                ],
              ),
              onLongPressMove: (pos) => GlassMenu.hoverAt(pos),
              onLongPressEnd: (pos) {
                final picked = GlassMenu.finish(pos);
                if (picked == null) return;
                if (picked == openItem) widget.onTap?.call();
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
