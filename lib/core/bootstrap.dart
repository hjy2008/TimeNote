import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/repositories/channel_repository.dart';
import '../data/repositories/schedule_repository.dart';
import '../services/background/notification_bridge.dart';
import '../services/background/notification_pipeline.dart';
import '../services/classification/zero_shot_classifier.dart';
import '../services/llm/llm_client.dart';
import '../services/llm/schedule_extractor.dart';
import '../services/logging/activity_log.dart';
import '../services/notifications/schedule_notifier.dart';

/// 启动装配：加载模型、构建管线、订阅原生通知流。
///
/// 收到通知 → Tier1 → Tier2（本地，~6ms）→ 若判定为日程，
/// **立即**触发 Tier3 大模型分析并落库（满足“判定即执行”）。
/// Tier3 使用当前激活的自定义渠道（多协议），切换渠道即时生效。
class AppBootstrap {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  AppBootstrap({required this.repository, required this.channelRepository});

  NotificationPipeline? pipeline;
  StreamSubscription? _subscription;

  Future<void> start() async {
    try {
      final classifier = await ZeroShotClassifier.load();
      final extractor = ScheduleExtractor(() {
        final active = channelRepository.active;
        return active == null ? null : LlmClient(active);
      });
      final p = NotificationPipeline(
        repository: repository,
        classifier: classifier,
        extractor: extractor,
      );
      pipeline = p;
      // 日志照旧全量记录；「提取失败」额外发一条系统通知提醒用户（后台也看得到）
      p.events.listen((event) {
        ActivityLog.instance.record(event);
        if (event.stage == PipelineStage.failed) {
          final notif = event.notification;
          final title = notif.title.trim().isNotEmpty
              ? notif.title.trim()
              : notif.text.trim();
          unawaited(ScheduleNotifier.instance.notifyExtractFailed(
            source: notif.appName,
            title: title,
            reason: event.reason,
          ));
        }
      });
      ActivityLog.instance.setClassifierReady(true);
      final bridge = NotificationBridge();
      _subscription = bridge.notifications.listen(p.handle);
    } catch (e) {
      // 模型/运行时不可用（如非 Android 环境）时降级为纯 UI，不阻塞启动
      debugPrint('AppBootstrap: pipeline init skipped -> $e');
      ActivityLog.instance.noteError('$e');
    }
  }

  void dispose() {
    _subscription?.cancel();
    pipeline?.dispose();
  }
}
