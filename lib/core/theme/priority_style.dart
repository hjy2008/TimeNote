import 'package:flutter/material.dart';

import '../../data/models/schedule_item.dart';

/// 优先级视觉映射：紧急=红 / 中等=黄 / 一般=蓝（默认）。
///
/// 颜色只在这一处定义：列表左侧图标、优先级过滤器、详情页选择器都复用，
/// 避免三处各写一套色值导致不一致。
class PriorityStyle {
  PriorityStyle._();

  /// 最紧急（红）
  static const Color urgent = Color(0xFFFF3B30);

  /// 中等（黄）
  static const Color medium = Color(0xFFFFB300);

  /// 一般（蓝，默认）
  static const Color normal = Color(0xFF0A84FF);

  static Color colorOf(SchedulePriority p) => switch (p) {
        SchedulePriority.high => urgent,
        SchedulePriority.medium => medium,
        SchedulePriority.low => normal,
      };

  static String labelOf(SchedulePriority p) => switch (p) {
        SchedulePriority.high => '紧急',
        SchedulePriority.medium => '中等',
        SchedulePriority.low => '一般',
      };

  /// 定义顺序是 low→high，展示/过滤按「紧急 → 中等 → 一般」
  static const List<SchedulePriority> displayOrder = [
    SchedulePriority.high,
    SchedulePriority.medium,
    SchedulePriority.low,
  ];
}
