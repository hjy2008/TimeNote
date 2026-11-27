import 'dart:async';

import '../../data/models/raw_notification.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/schedule_repository.dart';
import '../classification/zero_shot_classifier.dart';
import '../llm/schedule_extractor.dart';

/// 管线阶段（供 UI / 日志观察）
enum PipelineStage {
  received,
  rejected,
  detected,
  extracting,
  extracted,
  failed
}

class PipelineEvent {
  final PipelineStage stage;
  final RawNotification notification;
  final double? score;
  final ScheduleItem? item;

  /// 失败原因（仅 failed 阶段有值，用于日志与失败通知）
  final String? reason;
  const PipelineEvent(this.stage, this.notification,
      {this.score, this.item, this.reason});
}

/// 通知处理管线：Tier1 本地模型置信度判定 → Tier2 LLM 提取
///
/// 关键行为：**一旦本地模型判定为日程，立即触发 LLM 提取并落库**，
/// 用户几乎实时拿到结构化日程（而非延迟批处理）。
class NotificationPipeline {
  final ZeroShotClassifier _classifier;
  final ScheduleExtractor _extractor;
  final ScheduleRepository _repository;

  final _events = StreamController<PipelineEvent>.broadcast();
  Stream<PipelineEvent> get events => _events.stream;

  NotificationPipeline({
    required ScheduleRepository repository,
    required ZeroShotClassifier classifier,
    required ScheduleExtractor extractor,
  })  : _repository = repository,
        _classifier = classifier,
        _extractor = extractor;

  /// 处理一条新通知
  Future<void> handle(RawNotification notif) async {
    final text = notif.fullText;
    if (text.trim().isEmpty) return;
    _emit(PipelineEvent(PipelineStage.received, notif));

    // ── 端侧零样本分类（~6ms）──
    final result = await _classifier.classify(text);
    if (!result.isSchedule) {
      _emit(PipelineEvent(PipelineStage.rejected, notif, score: result.score));
      return;
    }

    // ── 判定为日程 → 立即 Tier3 提取 ──
    _emit(PipelineEvent(PipelineStage.detected, notif, score: result.score));
    _emit(PipelineEvent(PipelineStage.extracting, notif, score: result.score));
    final item = await _extractor.extract(notif.copyWith(score: result.score));
    if (item != null) {
      await _repository.add(item);
      _emit(PipelineEvent(PipelineStage.extracted, notif,
          score: result.score, item: item));
    } else {
      _emit(PipelineEvent(PipelineStage.failed, notif,
          score: result.score, reason: _extractor.lastError));
    }
  }

  /// 手动输入：跳过本地模型置信度判定，直接交给 LLM 提取。
  /// 返回抽取到的日程；null 表示失败（供 UI 做成功/失败反馈）。
  Future<ScheduleItem?> handleManual(String text) async {
    final t = text.trim();
    if (t.isEmpty) return null;
    final notif = RawNotification(
      id: 'manual_${DateTime.now().microsecondsSinceEpoch}',
      packageName: 'manual',
      appName: '手动输入',
      title: t,
      text: '',
      receivedAt: DateTime.now(),
    );
    _emit(PipelineEvent(PipelineStage.received, notif));
    _emit(PipelineEvent(PipelineStage.extracting, notif));
    final item = await _extractor.extract(notif.copyWith(score: 1.0));
    if (item != null) {
      await _repository.add(item);
      _emit(PipelineEvent(PipelineStage.extracted, notif, item: item));
    } else {
      _emit(PipelineEvent(PipelineStage.failed, notif,
          reason: _extractor.lastError));
    }
    return item;
  }

  void _emit(PipelineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  void dispose() {
    _events.close();
  }
}
