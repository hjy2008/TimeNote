import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../core/theme/press_scale.dart';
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
                    _HoldToClearPill(
                      onCleared: () => ActivityLog.instance.clear(),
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


/// 长按清空按钮：
///   · 按住时外圈进度环顺时针走满（1.5s），中途松手进度环倒退归零；
///   · 走满后按钮左右轻震，变为「对勾 + 已删除」，2.4s 后恢复。
class _HoldToClearPill extends StatefulWidget {
  final VoidCallback onCleared;
  const _HoldToClearPill({required this.onCleared});

  @override
  State<_HoldToClearPill> createState() => _HoldToClearPillState();
}

class _HoldToClearPillState extends State<_HoldToClearPill>
    with TickerProviderStateMixin {
  static const _holdDuration = Duration(milliseconds: 1500);

  late final AnimationController _progress;
  late final AnimationController _shake;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: _holdDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _onHoldComplete();
      });
    _shake = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
  }

  @override
  void dispose() {
    _progress.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _onHoldComplete() {
    if (_done) return;
    HapticFeedback.mediumImpact();
    _shake.forward(from: 0);
    setState(() => _done = true);
    widget.onCleared();
    Future.delayed(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      setState(() => _done = false);
      _progress.value = 0;
    });
  }

  void _startHold() {
    if (_done) return;
    HapticFeedback.selectionClick();
    _progress.forward(from: _progress.value);
  }

  void _cancelHold() {
    if (_done) return;
    // 中途松手：进度环倒退归零
    _progress.animateBack(
      0,
      duration: Duration(milliseconds: 120 + (_progress.value * 420).round()),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = context.fg(0.85);
    // 按住弹性放大 1.3 倍，松手弹性恢复
    return PressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _startHold(),
        onTapUp: (_) => _cancelHold(),
        onTapCancel: _cancelHold,
        child: AnimatedBuilder(
        animation: Listenable.merge([_progress, _shake]),
        builder: (context, _) {
          // 走满后的左右轻震（衰减正弦）
          final st = _shake.value;
          final dx = st == 0 || st == 1
              ? 0.0
              : math.sin(st * math.pi * 6) * 3.2 * (1 - st);

          final ringColor =
              _done ? const Color(0xFF00C2A8) : const Color(0xFFFF6B6B);

          return Transform.translate(
            offset: Offset(dx, 0),
            child: CustomPaint(
              foregroundPainter: _RingPainter(
                progress: _progress.value,
                color: ringColor,
                radius: 16,
              ),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _done
                      ? const Color(0xFF00C2A8).withOpacity(0.14)
                      : context.fg(0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: _done
                          ? const Color(0xFF00C2A8).withOpacity(0.55)
                          : context.fg(0.12)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: _done
                      ? [
                          Icon(Icons.check_rounded,
                              size: 15, color: Color(0xFF00C2A8)),
                          SizedBox(width: 5),
                          Text('已删除',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF00C2A8))),
                        ]
                      : [
                          Icon(Icons.delete_sweep_outlined, size: 15, color: fg),
                          SizedBox(width: 5),
                          Text('清空',
                              style: TextStyle(fontSize: 13, color: fg)),
                        ],
                ),
              ),
            ),
          );
        },
      ),
      ),
    );
  }
}

/// 沿按钮圆角矩形外圈从顶部顺时针绘制的进度环
class _RingPainter extends CustomPainter {
  final double progress; // 0..1
  final Color color;
  final double radius;

  _RingPainter({required this.progress, required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final rect = (Offset.zero & size).deflate(1.0);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final path = Path()..addRRect(rrect);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = color;

    if (progress >= 1.0) {
      canvas.drawPath(path, paint);
      return;
    }
    // 从顶部中心（圆角矩形周长 path 起点在左上角）开始顺时针
    final metric = path.computeMetrics().first;
    // 先把起点挪到顶部中点附近：直接从 0 开始也可，视觉上从左上角起
    final drawLen = metric.length * progress;
    canvas.drawPath(metric.extractPath(0, drawLen), paint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress || old.color != color;
}
