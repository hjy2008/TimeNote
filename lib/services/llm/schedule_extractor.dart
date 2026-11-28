import 'dart:convert';

import 'package:intl/intl.dart';

import '../../core/app_settings.dart';
import '../../core/tags/app_tag.dart';
import '../../data/models/raw_notification.dart';
import '../../data/models/schedule_item.dart';
import 'llm_client.dart';

/// Tier3：仅对已确认的日程调用大模型，做结构化信息提取。
///
/// 一旦 Tier2 判定为日程即**立即**调用（见 NotificationPipeline）。
/// 使用当前激活的自定义渠道（多协议），通过 clientProvider 动态获取，
/// 用户切换渠道后无需重启即可生效。
class ScheduleExtractor {
  final LlmClient? Function() clientProvider;

  /// 最近一次提取失败的原因（成功时为 null；用于日志和「提取失败」通知）
  String? lastError;

  ScheduleExtractor(this.clientProvider);

  static String _system(DateTime now) => '''
你是日程信息抽取助手。给定一条手机通知文本，请判断是否包含需要记录的日程或待办，并抽取结构化信息。
当前时间：${DateFormat('yyyy-MM-dd HH:mm').format(now)}（东八区）。

只输出 JSON，不要多余文字，字段：
{
  "is_schedule": true/false,
  "title": "简洁标题",
  "start_time": "ISO8601 或 null",
  "end_time": "ISO8601 或 null",
  "location": "地点或 null",
  "description": "关键补充信息或 null"
}
规则：相对时间（如“周五”“本周日”“明天”）基于当前时间换算为具体日期；时间缺失则 start_time 置 null。
标签不需要模型判断：识别出的日程默认使用用户在 App 里设置的「默认标签」，之后可手动调整。''';

  /// 返回 null 表示并非日程或调用失败（原因见 [lastError]）
  Future<ScheduleItem?> extract(RawNotification notif) async {
    lastError = null;
    try {
      final client = clientProvider();
      if (client == null) {
        lastError = '未配置可用的大模型渠道';
        return null;
      }
      final content = await client.complete(
        system: _system(DateTime.now()),
        user: notif.fullText,
      );
      final j = _parseJson(content);
      if (j['is_schedule'] == false) {
        lastError = '大模型判断这条不是日程';
        return null;
      }
      final settings = AppSettings.instance;
      final tagId = settings.tagById(settings.defaultTagId) != null
          ? settings.defaultTagId
          : TagCatalog.defaultTagId;
      return ScheduleItem.fromLlmJson(
        j,
        id: notif.id,
        sourceApp: notif.appName,
        rawText: notif.fullText,
        confidence: notif.score ?? 0,
        tagId: tagId,
      );
    } catch (e) {
      final text = e.toString();
      lastError =
          '调用大模型失败：${text.length > 80 ? '${text.substring(0, 80)}…' : text}';
      return null;
    }
  }

  /// 宽松解析：容忍 ```json 代码围栏等
  Map<String, dynamic> _parseJson(String s) {
    var t = s.trim();
    final i = t.indexOf('{');
    final j = t.lastIndexOf('}');
    if (i >= 0 && j > i) t = t.substring(i, j + 1);
    return jsonDecode(t) as Map<String, dynamic>;
  }
}
