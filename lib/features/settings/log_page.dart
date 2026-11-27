import 'package:flutter/material.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../services/background/notification_bridge.dart';
import '../../services/background/notification_pipeline.dart';
import '../../services/logging/activity_log.dart';

/// 日志页：收到的消息、每一级置信度判定结果、软件当前状态
class LogPage extends StatefulWidget {
  final ScheduleRepository? repository;
  final ChannelRepository channelRepository;
  final NotificationPipeline? pipeline;

  const LogPage({
    super.key,
    this.repository,
    required this.channelRepository,
    this.pipeline,
  });

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  bool _access = false;

  @override
  void initState() {
    super.initState();
    NotificationBridge().isNotificationAccessEnabled().then((v) {
      if (mounted) setState(() => _access = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Row(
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
                    const Text('日志',
                        style: TextStyle(
                            fontSize: 16, color: Colors.white)),
                  ],
                ),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: ActivityLog.instance,
                  builder: (context, _) {
                    final log = ActivityLog.instance;
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                      children: [
                        FadeSlideIn(child: _statusCard(log)),
                        const SizedBox(height: 20),
                        _title('处理记录 · ${log.entries.length}'),
                        const SizedBox(height: 10),
                        if (log.entries.isEmpty)
                          LiquidGlass(
                            radius: 20,
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              '还没有记录。收到通知后，或在主页点右下角输入消息，判定与提取结果都会显示在这里。',
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: Colors.white.withOpacity(0.55)),
                            ),
                          )
                        else
                          for (final e in log.entries) _entryCard(e),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusCard(ActivityLog log) {
    final active = widget.channelRepository.active;
    return LiquidGlass(
      radius: 24,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.monitor_heart_outlined,
                  size: 18, color: Colors.white70),
              const SizedBox(width: 8),
              const Text('当前状态',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ],
          ),
          const SizedBox(height: 10),
          _kv('处理引擎', widget.pipeline == null ? '未就绪' : log.engineState),
          _kv('通知使用权', _access ? '已开启' : '未开启'),
          _kv('本地分类模型', log.classifierReady ? '已加载 · structbert-tiny' : '未加载'),
          _kv('AI 渠道', active == null ? '未配置' : active.name),
          _kv('日程总数', '${widget.repository?.items.length ?? 0} 条'),
          _kv('收到 / 判为日程', '${log.received} / ${log.detected}'),
          _kv('已添加 / 提取失败', '${log.extracted} / ${log.failed}'),
          _kv(
              '最近事件',
              log.lastEventAt == null
                  ? '—'
                  : log.lastEventAt.toString().substring(0, 19)),
          if (log.lastError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('异常：${log.lastError}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFFF6B6B))),
            ),
        ],
      ),
    );
  }

  Widget _entryCard(LogEntry e) {
    final color = e.tone == LogTone.good
        ? const Color(0xFF00C2A8)
        : e.tone == LogTone.bad
            ? const Color(0xFFFF6B6B)
            : e.tone == LogTone.warn
                ? const Color(0xFFFFD166)
                : Colors.white70;
    final conf = e.confidence == null
        ? '—'
        : '${(e.confidence! * 100).toStringAsFixed(0)}%';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LiquidGlass(
        radius: 18,
        blur: 14,
        tint: 0.12,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(e.time.toString().substring(11, 19),
                    style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.white.withOpacity(0.45))),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(e.stage,
                      style: TextStyle(fontSize: 11, color: color)),
                ),
                const Spacer(),
                Text('置信度 $conf',
                    style: TextStyle(
                        fontSize: 11.5, color: Colors.white.withOpacity(0.6))),
              ],
            ),
            const SizedBox(height: 8),
            Text('${e.source}｜${e.message}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13.5, color: Colors.white, height: 1.35)),
            if (e.detail.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(e.detail,
                    style: TextStyle(
                        fontSize: 12, color: Colors.white.withOpacity(0.55))),
              ),
          ],
        ),
      ),
    );
  }

  Widget _title(String s) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 4),
        child: Text(s,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.white.withOpacity(0.55))),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 128,
              child: Text(k,
                  style: TextStyle(
                      fontSize: 13.5,
                      color: Colors.white.withOpacity(0.6))),
            ),
            Expanded(
              child: Text(v,
                  style: const TextStyle(
                      fontSize: 13.5, color: Colors.white)),
            ),
          ],
        ),
      );
}
