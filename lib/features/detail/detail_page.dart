import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/theme/liquid_glass.dart';
import '../../core/theme/priority_style.dart';
import '../../data/models/schedule_item.dart';
import '../../core/theme/app_theme.dart';

/// 日程详情页（含优先级设置）
class DetailPage extends StatefulWidget {
  final ScheduleItem item;

  /// 优先级变更回调（null = 只读展示）
  final Future<void> Function(SchedulePriority priority)? onPriorityChanged;

  DetailPage({super.key, required this.item, this.onPriorityChanged});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  late SchedulePriority _priority = widget.item.priority;

  Future<void> _setPriority(SchedulePriority p) async {
    if (p == _priority) return;
    HapticFeedback.selectionClick();
    setState(() => _priority = p);
    final cb = widget.onPriorityChanged;
    if (cb != null) await cb(p);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final fmt = DateFormat('yyyy年M月d日 HH:mm');
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              Row(
                children: [
                  GlassCard(
                    radius: 18,
                    blur: 14,
                    padding: EdgeInsets.all(9),
                    onTap: () => Navigator.of(context).pop(),
                    child: Icon(Icons.arrow_back_ios_new_rounded,
                        size: 16, color: context.fg(1)),
                  ),
                  SizedBox(width: 12),
                  Text('日程详情',
                      style: TextStyle(fontSize: 16, color: context.fg(0.8))),
                ],
              ),
              SizedBox(height: 20),
              GlassCard(
                radius: 26,
                padding: EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: context.fg(1),
                            height: 1.3)),
                    SizedBox(height: 18),
                    _row(context, Icons.schedule_rounded,
                        item.startTime == null
                            ? '时间待定'
                            : fmt.format(item.startTime!)),
                    if (item.endTime != null)
                      _row(context, Icons.event_available_rounded,
                          '结束 ${fmt.format(item.endTime!)}'),
                    if (item.location != null && item.location!.isNotEmpty)
                      _row(context, Icons.place_outlined, item.location!),
                  ],
                ),
              ),
              SizedBox(height: 14),
              _priorityCard(context),
              SizedBox(height: 14),
              if (item.description != null &&
                  item.description!.isNotEmpty) ...[
                GlassCard(
                  radius: 22,
                  padding: EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('说明',
                          style: TextStyle(
                              fontSize: 13, color: context.fg(0.55))),
                      SizedBox(height: 8),
                      Text(item.description!,
                          style: TextStyle(
                              fontSize: 15,
                              height: 1.6,
                              color: context.fg(1))),
                    ],
                  ),
                ),
                SizedBox(height: 14),
              ],
              GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('来源',
                            style: TextStyle(
                                fontSize: 13, color: context.fg(0.54))),
                        SizedBox(width: 8),
                        Text(item.sourceApp,
                            style: TextStyle(
                                fontSize: 13, color: context.fg(1))),
                        Spacer(),
                        Text(
                            '置信度 ${(item.confidence * 100).toStringAsFixed(0)}%',
                            style: TextStyle(
                                fontSize: 12, color: context.fg(0.6))),
                      ],
                    ),
                    Divider(color: context.fg(0.24), height: 24),
                    Text('原始通知',
                        style: TextStyle(
                            fontSize: 13, color: context.fg(0.5))),
                    SizedBox(height: 6),
                    Text(item.rawText,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: context.fg(0.75))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 优先级选择：紧急（红）/ 中等（黄）/ 一般（蓝）
  Widget _priorityCard(BuildContext context) {
    return GlassCard(
      radius: 22,
      padding: EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('优先级',
                  style: TextStyle(fontSize: 13, color: context.fg(0.55))),
              Spacer(),
              Text('识别为日程时默认「一般」',
                  style: TextStyle(fontSize: 11, color: context.fg(0.4))),
            ],
          ),
          SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0;
                  i < PriorityStyle.displayOrder.length;
                  i++) ...[
                if (i > 0) SizedBox(width: 10),
                Expanded(
                  child: _priorityChip(
                      context, PriorityStyle.displayOrder[i]),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _priorityChip(BuildContext context, SchedulePriority p) {
    final color = PriorityStyle.colorOf(p);
    final selected = _priority == p;
    return GestureDetector(
      onTap: () => _setPriority(p),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.18) : context.fg(0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? color : context.fg(0.14)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            SizedBox(width: 6),
            Text(PriorityStyle.labelOf(p),
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? color : context.fg(0.7))),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.fg(0.7)),
          SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 15, color: context.fg(1), height: 1.4)),
          ),
        ],
      ),
    );
  }
}
