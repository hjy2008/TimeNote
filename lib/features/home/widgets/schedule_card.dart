import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/glass_menu.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../data/models/schedule_item.dart';

/// 单条日程的液态玻璃卡片
class ScheduleCard extends StatelessWidget {
  final ScheduleItem item;
  final VoidCallback? onTap;
  final VoidCallback? onCopy;
  final VoidCallback? onDelete;

  const ScheduleCard({
    super.key,
    required this.item,
    this.onTap,
    this.onCopy,
    this.onDelete,
  });

  Color get _accent {
    switch (item.priority) {
      case SchedulePriority.high:
        return const Color(0xFFFF6B6B);
      case SchedulePriority.medium:
        return const Color(0xFF0A84FF);
      case SchedulePriority.low:
        return const Color(0xFF00C2A8);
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
        onTap: () => onTap?.call());
    final copyItem = GlassMenuItem(
        icon: Icons.copy_all_rounded,
        label: '复制原文',
        onTap: () => onCopy?.call());
    final deleteItem = GlassMenuItem(
        icon: Icons.delete_outline_rounded,
        label: '删除',
        destructive: true,
        onTap: () => onDelete?.call());

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LiquidGlass(
        onTap: onTap,
        refract: true,
        padding: const EdgeInsets.all(16),
        onLongPressStart: (rect) => GlassMenu.show(
          context,
          anchor: rect,
          items: [
            openItem,
            if (onCopy != null) copyItem,
            if (onDelete != null) deleteItem,
          ],
        ),
        onLongPressMove: (pos) => GlassMenu.hoverAt(pos),
        onLongPressEnd: (pos) {
          final picked = GlassMenu.finish(pos);
          if (picked == null) return;
          if (picked == openItem) onTap?.call();
          if (picked == copyItem) onCopy?.call();
          if (picked == deleteItem) onDelete?.call();
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 左侧色条 + 图标
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: _accent.withOpacity(0.22),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _accent.withOpacity(0.5)),
              ),
              child: Icon(Icons.event_available_rounded, color: _accent, size: 22),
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
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.schedule_rounded,
                          size: 14, color: Colors.white.withOpacity(0.7)),
                      const SizedBox(width: 4),
                      Text(timeText,
                          style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.white.withOpacity(0.75))),
                    ],
                  ),
                  if (item.location != null && item.location!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.place_outlined,
                            size: 14, color: Colors.white.withOpacity(0.7)),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            item.location!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.white.withOpacity(0.75)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            // 来源 app 小标签
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                item.sourceApp,
                style: TextStyle(
                    fontSize: 10.5, color: Colors.white.withOpacity(0.8)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
