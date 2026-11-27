import 'package:flutter/foundation.dart';

import '../background/notification_pipeline.dart';

/// 日志条目的语气（用于着色）
enum LogTone { neutral, good, warn, bad }

/// 一条可展示的处理记录
class LogEntry {
  final DateTime time;
  final String source;
  final String message;
  final String stage;
  final String detail;
  final double? confidence;
  final LogTone tone;

  const LogEntry({
    required this.time,
    required this.source,
    required this.message,
    required this.stage,
    required this.detail,
    this.confidence,
    this.tone = LogTone.neutral,
  });
}

/// 全局运行日志 / 当前状态（内存态，最多保留 200 条）。
///
/// 订阅 NotificationPipeline.events：每一条收到的消息、Tier1/Tier2 的
/// 置信度判定、Tier3 提取结果都会记录；设置页与日志页通过
/// ListenableBuilder 观察本对象。
class ActivityLog extends ChangeNotifier {
  ActivityLog._();
  static final instance = ActivityLog._();

  final List<LogEntry> _entries = [];
  List<LogEntry> get entries => List.unmodifiable(_entries);

  int received = 0;
  int rejected = 0;
  int detected = 0;
  int extracted = 0;
  int failed = 0;
  DateTime? lastEventAt;

  bool classifierReady = false;
  String? lastError;

  String get engineState => classifierReady ? '运行中' : '未就绪';

  void setClassifierReady(bool value) {
    if (classifierReady == value) return;
    classifierReady = value;
    notifyListeners();
  }

  void noteError(String message) {
    lastError = message;
    notifyListeners();
  }

  /// 清空全部处理记录与统计计数（日志页「清空」按钮）
  void clear() {
    _entries.clear();
    received = 0;
    rejected = 0;
    detected = 0;
    extracted = 0;
    failed = 0;
    lastEventAt = null;
    lastError = null;
    notifyListeners();
  }

  void record(PipelineEvent e) {
    final notif = e.notification;
    switch (e.stage) {
      case PipelineStage.received:
        received++;
        _add(LogEntry(
          time: DateTime.now(),
          source: notif.appName,
          message: notif.fullText,
          stage: '收到消息',
          detail: '待判定',
        ));
        break;
      case PipelineStage.rejected:
        rejected++;
        _add(LogEntry(
          time: DateTime.now(),
          source: notif.appName,
          message: notif.fullText,
          stage: '判定为非日程',
          detail: '本地模型置信度低于阈值',
          confidence: e.score,
          tone: LogTone.warn,
        ));
        break;
      case PipelineStage.detected:
        detected++;
        _add(LogEntry(
          time: DateTime.now(),
          source: notif.appName,
          message: notif.fullText,
          stage: '判定为日程',
          detail: '立即触发 AI 提取',
          confidence: e.score,
          tone: LogTone.good,
        ));
        break;
      case PipelineStage.extracting:
        _add(LogEntry(
          time: DateTime.now(),
          source: notif.appName,
          message: notif.fullText,
          stage: 'AI 提取中',
          detail: '调用当前大模型渠道',
          confidence: e.score,
        ));
        break;
      case PipelineStage.extracted:
        extracted++;
        _add(LogEntry(
          time: DateTime.now(),
          source: notif.appName,
          message: notif.fullText,
          stage: '已添加日程',
          detail: e.item?.title ?? '',
          confidence: e.score,
          tone: LogTone.good,
        ));
        break;
      case PipelineStage.failed:
        failed++;
        _add(LogEntry(
          time: DateTime.now(),
          source: notif.appName,
          message: notif.fullText,
          stage: '提取失败',
          detail: e.reason ?? '渠道未配置或请求失败',
          confidence: e.score,
          tone: LogTone.bad,
        ));
        break;
    }
    lastEventAt = DateTime.now();
    notifyListeners();
  }

  void _add(LogEntry entry) {
    _entries.insert(0, entry);
    if (_entries.length > 200) _entries.removeRange(200, _entries.length);
  }
}
