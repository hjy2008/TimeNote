import 'package:intl/intl.dart';

/// 日程优先级
enum SchedulePriority { low, medium, high }

/// 提取完成的一条日程（由 Tier3 LLM 结构化输出后落地）
class ScheduleItem {
  final String id;
  final String title;
  final DateTime? startTime;
  final DateTime? endTime;
  final String? location;
  final String? description;
  final String sourceApp;
  final String rawText;

  /// Tier2 本地零样本分类得分（0~1）
  final double confidence;
  final SchedulePriority priority;
  final DateTime createdAt;

  /// 是否已标记完成（列表页左滑/右滑切换）
  final bool completed;

  /// 删除时间：非空表示这条在「回收站」里（软删除，可恢复 / 永久删除）
  final DateTime? deletedAt;

  const ScheduleItem({
    required this.id,
    required this.title,
    this.startTime,
    this.endTime,
    this.location,
    this.description,
    required this.sourceApp,
    required this.rawText,
    required this.confidence,
    this.priority = SchedulePriority.low,
    required this.createdAt,
    this.completed = false,
    this.deletedAt,
  });

  /// 是否在回收站里
  bool get isTrashed => deletedAt != null;

  /// 是否已过期
  bool get isPast {
    final t = endTime ?? startTime;
    return t != null && t.isBefore(DateTime.now());
  }

  /// 简短时间标签
  String get timeLabel {
    final fmt = DateFormat('MM月dd日 HH:mm');
    if (startTime == null) return '时间待定';
    if (endTime == null) return fmt.format(startTime!);
    return '${fmt.format(startTime!)} - ${DateFormat('HH:mm').format(endTime!)}';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'start_time': startTime?.millisecondsSinceEpoch,
        'end_time': endTime?.millisecondsSinceEpoch,
        'location': location,
        'description': description,
        'source_app': sourceApp,
        'raw_text': rawText,
        'confidence': confidence,
        'priority': priority.index,
        'completed': completed ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
        'deleted_at': deletedAt?.millisecondsSinceEpoch,
      };

  factory ScheduleItem.fromMap(Map<String, dynamic> m) => ScheduleItem(
        id: m['id'] as String,
        title: m['title'] as String,
        startTime: m['start_time'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(m['start_time'] as int),
        endTime: m['end_time'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(m['end_time'] as int),
        location: m['location'] as String?,
        description: m['description'] as String?,
        sourceApp: m['source_app'] as String? ?? '未知',
        rawText: m['raw_text'] as String? ?? '',
        confidence: (m['confidence'] as num?)?.toDouble() ?? 0.0,
        priority: _priorityFromMap(m['priority']),
        completed: (m['completed'] as int?) == 1,
        deletedAt: m['deleted_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(m['deleted_at'] as int),
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
      );

  ScheduleItem copyWith({
    String? id,
    bool? completed,
    SchedulePriority? priority,
    DateTime? deletedAt,
  }) =>
      ScheduleItem(
        id: id ?? this.id,
        title: title,
        startTime: startTime,
        endTime: endTime,
        location: location,
        description: description,
        sourceApp: sourceApp,
        rawText: rawText,
        confidence: confidence,
        priority: priority ?? this.priority,
        completed: completed ?? this.completed,
        deletedAt: deletedAt ?? this.deletedAt,
        createdAt: createdAt,
      );

  /// 旧库/异常数据兜底：非法值回落为「一般（蓝）」
  static SchedulePriority _priorityFromMap(Object? v) {
    final i = (v as num?)?.toInt();
    if (i == null || i < 0 || i >= SchedulePriority.values.length) {
      return SchedulePriority.low;
    }
    return SchedulePriority.values[i];
  }

  /// 从 LLM 返回的 JSON 构造（时间字符串转 DateTime）
  factory ScheduleItem.fromLlmJson(
    Map<String, dynamic> j, {
    required String id,
    required String sourceApp,
    required String rawText,
    required double confidence,
  }) {
    DateTime? parse(Object? v) {
      if (v == null) return null;
      try {
        return DateTime.parse(v.toString());
      } catch (_) {
        return null;
      }
    }

    final rawTitle = j['title']?.toString().trim() ?? '';
    final fallbackTitle = rawText.length <= 20
        ? rawText
        : rawText.substring(0, 20);
    return ScheduleItem(
      id: id,
      title: rawTitle.isNotEmpty ? rawTitle : fallbackTitle,
      startTime: parse(j['start_time']),
      endTime: parse(j['end_time']),
      location: j['location']?.toString(),
      description: j['description']?.toString(),
      sourceApp: sourceApp,
      rawText: rawText,
      confidence: confidence,
      // 识别出的日程统一默认「一般（蓝）」，用户可在卡片长按菜单 /
      // 详情页再手动调高优先级。
      priority: SchedulePriority.low,
      createdAt: DateTime.now(),
    );
  }
}
