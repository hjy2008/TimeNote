import 'dart:async';

import '../../data/models/raw_notification.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/schedule_repository.dart';
import '../classification/keyword_filter.dart';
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
  const PipelineEvent(this.stage, this.notification, {this.score, this.item});
}

/// 通知处理管线：Tier1 关键词 → Tier2 本地模型 → Tier3 LLM 提取
///
/// 关键行为：**一旦 Tier2 判定为日程，立即触发 Tier3 LLM 提取并落库**，
/// 用户几乎实时拿到结构化日程（而非延迟批处理）。
class NotificationPipeline {
  final KeywordFilter _keyword;
  final ZeroShotClassifier _classifier;
  final ScheduleExtractor _extractor;
  final ScheduleRepository _repository;

  final _events = StreamController<PipelineEvent>.broadcast();
  Stream<PipelineEvent> get events => _events.stream;

  NotificationPipeline({
    required ScheduleRepository repository,
    required ZeroShotClassifier classifier,
    required ScheduleExtractor extractor,
    KeywordFilter keyword = const KeywordFilter(),
  })  : _repository = repository,
        _classifier = classifier,
        _extractor = extractor,
        _keyword = keyword;

  /// 处理一条新通知
  Future<void> handle(RawNotification notif) async {
    final text = notif.fullText;
    if (text.trim().isEmpty) return;
    _emit(PipelineEvent(PipelineStage.received, notif));

    // ── Tier1：关键词预过滤（≈0 成本）──
    final kf = _keyword.evaluate(text);
    if (kf.reject) {
      _emit(PipelineEvent(PipelineStage.rejected, notif));
      return;
    }

    // ── Tier2：端侧零样本分类（~6ms）──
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
      _emit(PipelineEvent(PipelineStage.failed, notif, score: result.score));
    }
  }

  void _emit(PipelineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  void dispose() {
    _events.close();
  }
}
