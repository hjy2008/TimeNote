import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/liquid_glass.dart';
import '../../data/models/schedule_item.dart';

/// 日程详情页
class DetailPage extends StatelessWidget {
  final ScheduleItem item;
  const DetailPage({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('yyyy年M月d日 HH:mm');
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              Row(
                children: [
                  LiquidGlass(
                    radius: 18,
                    blur: 14,
                    padding: const EdgeInsets.all(9),
                    onTap: () => Navigator.of(context).pop(),
                    child: const Icon(Icons.arrow_back_ios_new_rounded,
                        size: 16, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Text('日程详情',
                      style: TextStyle(
                          fontSize: 16,
                          color: Colors.white.withOpacity(0.8))),
                ],
              ),
              const SizedBox(height: 20),
              LiquidGlass(
                radius: 26,
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title,
                        style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.3)),
                    const SizedBox(height: 18),
                    _row(Icons.schedule_rounded,
                        item.startTime == null
                            ? '时间待定'
                            : fmt.format(item.startTime!)),
                    if (item.endTime != null)
                      _row(Icons.event_available_rounded,
                          '结束 ${fmt.format(item.endTime!)}'),
                    if (item.location != null && item.location!.isNotEmpty)
                      _row(Icons.place_outlined, item.location!),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (item.description != null &&
                  item.description!.isNotEmpty) ...[
                LiquidGlass(
                  radius: 22,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('说明',
                          style: TextStyle(
                              fontSize: 13,
                              color: Colors.white.withOpacity(0.55))),
                      const SizedBox(height: 8),
                      Text(item.description!,
                          style: const TextStyle(
                              fontSize: 15,
                              height: 1.6,
                              color: Colors.white)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              LiquidGlass(
                radius: 22,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('来源',
                            style: TextStyle(
                                fontSize: 13, color: Colors.white54)),
                        const SizedBox(width: 8),
                        Text(item.sourceApp,
                            style: const TextStyle(
                                fontSize: 13, color: Colors.white)),
                        const Spacer(),
                        Text(
                            '置信度 ${(item.confidence * 100).toStringAsFixed(0)}%',
                            style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withOpacity(0.6))),
                      ],
                    ),
                    const Divider(color: Colors.white24, height: 24),
                    Text('原始通知',
                        style: TextStyle(
                            fontSize: 13, color: Colors.white.withOpacity(0.5))),
                    const SizedBox(height: 6),
                    Text(item.rawText,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: Colors.white.withOpacity(0.75))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.white.withOpacity(0.7)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 15, color: Colors.white, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
