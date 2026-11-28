import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/app_settings.dart';
import '../../../core/tags/app_tag.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/glass_menu.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/theme/tag_icon.dart';
import '../../../data/models/schedule_item.dart';
import 'swipe_actions.dart';

/// 单条日程的卡片（右滑完成 / 左滑删除，完成时弹簧回弹；长按改标签）
class ScheduleCard extends StatefulWidget {
  final ScheduleItem item;
  final VoidCallback? onTap;
  final VoidCallback? onCopy;
  final VoidCallback? onDelete;

  /// 右滑切换完成状态
  final VoidCallback? onToggleDone;

  /// 长按菜单里快速切换标签（传标签 id）
  final ValueChanged<String>? onSetTag;

  /// 标记完成后要退场（「未完成」筛选下）：先显示完成态，再向中间收缩
  /// 淡出、高度收起，最后回调 [onExitComplete] 让主页把这条移除。
  final bool exitOnComplete;

  /// 退场动画结束（主页收到后从列表移除这张卡）
  final VoidCallback? onExitComplete;

  ScheduleCard({
    super.key,
    required this.item,
    this.onTap,
    this.onCopy,
    this.onDelete,
    this.onToggleDone,
    this.onSetTag,
    this.exitOnComplete = false,
    this.onExitComplete,
  });

  @override
  State<ScheduleCard> createState() => _ScheduleCardState();
}

class _ScheduleCardState extends State<ScheduleCard>
    with TickerProviderStateMixin {
  /// 完成状态切换时的弹簧回弹（elasticOut 会轻微过冲再落回）
  late final AnimationController _pop;
  late final Animation<double> _scale;

  /// 完成后的退场动画：0~0.34 停在完成态，之后收缩淡出 + 高度收起
  late final AnimationController _exit;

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
    _exit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onExitComplete?.call();
        }
      });
    if (widget.exitOnComplete) _exit.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant ScheduleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.completed != widget.item.completed) {
      _pop.forward(from: 0.0);
    }
    if (widget.exitOnComplete && !oldWidget.exitOnComplete) {
      _exit.forward(from: 0);
    } else if (!widget.exitOnComplete &&
        oldWidget.exitOnComplete &&
        _exit.value != 0) {
      // 中途切换了筛选 / 取消了这次完成：立刻恢复成正常卡片
      _exit.value = 0;
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    _exit.dispose();
    super.dispose();
  }

  /// 标签：被删除的标签兜底到默认标签，卡片不会出现空图标
  AppTag get _tag => AppSettings.instance.tagFor(item.tagId);

  /// 左侧图标颜色 = 标签颜色
  Color get _accent => Color(_tag.color);

  /// 长按菜单里标签名太长时截断，避免撑破菜单宽度
  static String _menuLabel(String name) {
    final runes = name.runes.toList();
    if (runes.length <= 7) return name;
    return '${String.fromCharCodes(runes.take(7))}…';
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

    // 标签快捷项：最多内联 5 个，更多时走「更多标签…」面板
    final tags = AppSettings.instance.tags;
    final inlineTags = tags.take(5).toList();
    final tagItems = <GlassMenuItem>[];
    for (final tag in inlineTags) {
      tagItems.add(GlassMenuItem(
        icon: TagIcons.dataOf(tag.icon),
        iconWidget: tag.hasImage ? TagIcon(tag: tag, size: 17) : null,
        label: '设为「${_menuLabel(tag.name)}」',
        onTap: () => widget.onSetTag?.call(tag.id),
      ));
    }
    final moreItem = tags.length > inlineTags.length
        ? GlassMenuItem(
            icon: Icons.more_horiz_rounded,
            label: '更多标签…',
            onTap: _openTagPicker,
          )
        : null;

    // RepaintBoundary：列表滚动时平移已光栅化的卡片，不再整卡重绘
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _exit,
        builder: (context, child) {
          final t = _exit.value;
          // 0~0.34 先停留在完成态（划掉线 + 灰勾 + 弹簧回弹），
          // 之后向卡片中心收缩淡出，最后把高度收到 0，下方卡片平滑补位。
          final shrink = Curves.easeInCubic
              .transform(((t - 0.34) / 0.42).clamp(0.0, 1.0));
          final collapse = Curves.easeInOutCubic
              .transform(((t - 0.62) / 0.38).clamp(0.0, 1.0));
          return Align(
            alignment: Alignment.topCenter,
            heightFactor: (1 - collapse).clamp(0.0, 1.0),
            child: Opacity(
              opacity: (1 - shrink).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 1 - 0.75 * shrink,
                alignment: Alignment.center,
                child: child,
              ),
            ),
          );
        },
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
                  if (widget.onSetTag != null) ...[
                    ...tagItems,
                    if (moreItem != null) moreItem,
                  ],
                  if (widget.onCopy != null) copyItem,
                  if (widget.onDelete != null) deleteItem,
                ],
              ),
              onLongPressMove: (pos) => GlassMenu.hoverAt(pos),
              onLongPressEnd: (pos) {
                final picked = GlassMenu.finish(pos);
                if (picked == null) return;
                if (picked == openItem) {
                  widget.onTap?.call();
                } else if (picked == copyItem) {
                  widget.onCopy?.call();
                } else if (picked == deleteItem) {
                  widget.onDelete?.call();
                } else if (picked == moreItem) {
                  _openTagPicker();
                } else {
                  // 标签项：松手结算模式（菜单不保留）下也走这里触发
                  picked.onTap?.call();
                }
              },
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 左侧色条 + 标签图标（已完成变灰勾）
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
                    child: Center(
                      child: item.completed
                          ? Icon(Icons.check_rounded,
                              color: context.fg(0.55), size: 22)
                          : TagIcon(tag: _tag, size: 22),
                    ),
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
      ),
    );
  }

  /// 标签多于 5 个时：底部面板列出全部标签给用户挑
  Future<void> _openTagPicker() async {
    final tags = AppSettings.instance.tags;
    final palette = context.palette;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: palette.panelFill,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
            20, 18, 20, 20 + MediaQuery.of(ctx).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('选择标签',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: ctx.fg(1))),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final tag in tags)
                  GestureDetector(
                    onTap: () => Navigator.of(ctx).pop(tag.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Color(tag.color).withOpacity(0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Color(tag.color).withOpacity(0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TagIcon(tag: tag, size: 15),
                          const SizedBox(width: 6),
                          Text(tag.name,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: ctx.fg(1),
                                  fontWeight: FontWeight.w500)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) widget.onSetTag?.call(picked);
  }
}
