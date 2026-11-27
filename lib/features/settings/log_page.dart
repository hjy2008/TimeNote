import 'package:flutter/material.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../services/background/notification_bridge.dart';
import '../../services/background/notification_pipeline.dart';
import '../../services/logging/activity_log.dart';
import '../../core/theme/app_theme.dart';

/// 日志页：收到的消息、每一级置信度判定结果、软件当前状态
class LogPage extends StatefulWidget {
  final ScheduleRepository? repository;
  final ChannelRepository channelRepository;
  final NotificationPipeline? pipeline;

  LogPage({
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

  /// 清空确认：清空后不可恢复
  void _confirmClear() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor:
            context.isDark ? const Color(0xFF1A2350) : const Color(0xFFE6EBF8),
        title: Text('清空日志',
            style: TextStyle(color: context.fg(1), fontSize: 17)),
        content: Text('将清除全部处理记录与统计计数，此操作不可恢复。',
            style: TextStyle(color: context.fg(0.70), fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('取消', style: TextStyle(color: context.fg(0.70))),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              ActivityLog.instance.clear();
            },
            child: const Text('清空',
                style: TextStyle(
                    color: Color(0xFFFF6B6B),
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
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
                padding: EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Row(
                  children: [
                    GlassCard(
                      radius: 18,
                      blur: 14,
                      padding: EdgeInsets.all(9),
                      onTap: () => Navigator.of(context).pop(),
                      child: Icon(Icons.arrow_back_ios_new_rounded,
                          size: 16, color: context.fg(1)),
                    ),
                    SizedBox(width: 12),
                    Text('日志',
                        style: TextStyle(
                            fontSize: 16, color: context.fg(1))),
                    Spacer(),
                    GlassCard(
                      radius: 16,
                      tint: 0.14,
                      padding: EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      onTap: _confirmClear,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.delete_sweep_outlined,
                              size: 15, color: context.fg(0.85)),
                          SizedBox(width: 5),
                          Text('清空',
                              style: TextStyle(
                                  fontSize: 13, color: context.fg(0.85))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: ActivityLog.instance,
                  builder: (context, _) {
                    final log = ActivityLog.instance;
                    return ListView(
                      padding: EdgeInsets.fromLTRB(20, 6, 20, 40),
                      children: [
                        FadeSlideIn(child: _statusCard(log)),
                        SizedBox(height: 20),
                        _title('处理记录 · ${log.entries.length}'),
                        SizedBox(height: 10),
                        if (log.entries.isEmpty)
                          GlassCard(
                            radius: 20,
                            padding: EdgeInsets.all(20),
                            child: Text(
                              '还没有记录。收到通知后，或在主页点右下角输入消息，判定与提取结果都会显示在这里。',
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.5,
                                  color: context.fg(0.55)),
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
    return GlassCard(
      radius: 24,
      padding: EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.monitor_heart_outlined,
                  size: 18, color: context.fg(0.70)),
              SizedBox(width: 8),
              Text('当前状态',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: context.fg(1))),
            ],
          ),
          SizedBox(height: 10),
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
              padding: EdgeInsets.only(top: 6),
              child: Text('异常：${log.lastError}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: Color(0xFFFF6B6B))),
            ),
        ],
      ),
    );
  }

  Widget _entryCard(LogEntry e) {
    final color = e.tone == LogTone.good
        ? Color(0xFF00C2A8)
        : e.tone == LogTone.bad
            ? Color(0xFFFF6B6B)
            : e.tone == LogTone.warn
                ? Color(0xFFFFD166)
                : context.fg(0.70);
    final conf = e.confidence == null
        ? '—'
        : '${(e.confidence! * 100).toStringAsFixed(0)}%';
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: 18,
        blur: 14,
        tint: 0.12,
        padding: EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(e.time.toString().substring(11, 19),
                    style: TextStyle(
                        fontSize: 11.5,
                        color: context.fg(0.45))),
                SizedBox(width: 8),
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(e.stage,
                      style: TextStyle(fontSize: 11, color: color)),
                ),
                Spacer(),
                Text('置信度 $conf',
                    style: TextStyle(
                        fontSize: 11.5, color: context.fg(0.6))),
              ],
            ),
            SizedBox(height: 8),
            Text('${e.source}｜${e.message}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13.5, color: context.fg(1), height: 1.35)),
            if (e.detail.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(e.detail,
                    style: TextStyle(
                        fontSize: 12, color: context.fg(0.55))),
              ),
          ],
        ),
      ),
    );
  }

  Widget _title(String s) => Padding(
        padding: EdgeInsets.only(left: 6, bottom: 4),
        child: Text(s,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.fg(0.55))),
      );

  Widget _kv(String k, String v) => Padding(
        padding: EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 128,
              child: Text(k,
                  style: TextStyle(
                      fontSize: 13.5,
                      color: context.fg(0.6))),
            ),
            Expanded(
              child: Text(v,
                  style: TextStyle(
                      fontSize: 13.5, color: context.fg(1))),
            ),
          ],
        ),
      );
}
