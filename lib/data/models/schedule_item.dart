import 'package:intl/intl.dart';

import '../../core/tags/app_tag.dart';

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

  /// 标签 id（2.15.0 起取代原「优先级」；默认 `normal` = 一般）
  final String tagId;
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
    this.tagId = TagCatalog.defaultTagId,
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
        'tag_id': tagId,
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
        tagId: _tagIdFromMap(m),
        completed: (m['completed'] as int?) == 1,
        deletedAt: m['deleted_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(m['deleted_at'] as int),
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
      );

  ScheduleItem copyWith({
    String? id,
    bool? completed,
    String? tagId,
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
        tagId: tagId ?? this.tagId,
        completed: completed ?? this.completed,
        deletedAt: deletedAt ?? this.deletedAt,
        createdAt: createdAt,
      );

  /// 详情页编辑后的新快照：标题 / 开始时间 / 结束时间 / 地点
  /// （时间为 null 表示「时间待定」，地点为 null 表示清空）。
  ScheduleItem withDetails({
    required String title,
    required DateTime? startTime,
    required DateTime? endTime,
    required String? location,
  }) =>
      ScheduleItem(
        id: id,
        title: title,
        startTime: startTime,
        endTime: endTime,
        location: location,
        description: description,
        sourceApp: sourceApp,
        rawText: rawText,
        confidence: confidence,
        tagId: tagId,
        completed: completed,
        deletedAt: deletedAt,
        createdAt: createdAt,
      );

  /// 旧库 / 异常数据兜底：没有 tag_id 时按 2.14 及更早的 priority 映射
  /// （0=一般 / 1=中等 / 2=紧急），再不行回落「一般」。
  static String _tagIdFromMap(Map<String, dynamic> m) {
    final raw = m['tag_id'];
    if (raw is String && raw.isNotEmpty) return raw;
    return TagCatalog.legacyTagIdForPriority(m['priority']);
  }

  /// 从 LLM 返回的 JSON 构造（时间字符串转 DateTime）。
  ///
  /// 标签不由模型判断：由调用方传入用户设置的默认标签（[tagId]）。
  factory ScheduleItem.fromLlmJson(
    Map<String, dynamic> j, {
    required String id,
    required String sourceApp,
    required String rawText,
    required double confidence,
    String tagId = TagCatalog.defaultTagId,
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
      // 识别出的日程统一使用用户设置的默认标签（默认「一般（蓝）」），
      // 用户可在卡片长按菜单 / 详情页再手动改。
      tagId: tagId,
      createdAt: DateTime.now(),
    );
  }
}
