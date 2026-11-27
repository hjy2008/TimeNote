import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../core/constants.dart';
import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../data/models/llm_channel.dart';
import '../../services/background/message_guard.dart';
import '../../services/background/notification_bridge.dart';
import '../../services/background/notification_pipeline.dart';
import '../../services/logging/activity_log.dart';
import 'llm_channels_page.dart';
import 'log_page.dart';
import 'message_guard_page.dart';
import '../../core/theme/app_theme.dart';

/// 设置页：阈值、通知权限、大模型渠道、日志、关于
class SettingsPage extends StatefulWidget {
  final ChannelRepository channelRepository;
  final ScheduleRepository? repository;
  final NotificationPipeline? pipeline;
  SettingsPage({
    super.key,
    required this.channelRepository,
    this.repository,
    this.pipeline,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  double _threshold = AppConstants.scheduleThreshold;
  final _bridge = NotificationBridge();
  bool _access = false;

  @override
  void initState() {
    super.initState();
    _bridge.isNotificationAccessEnabled().then((v) {
      if (mounted) setState(() => _access = v);
    });
    // 消息保障摘要：进设置页时顺手刷新（后台白名单可能刚从系统里改过）
    MessageGuardController.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              FadeSlideIn(child: _topBar()),
              SizedBox(height: 20),
              FadeSlideIn(delay: Duration(milliseconds: 40), child: _thresholdSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 90), child: _permissionSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 120), child: _messageGuardSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 140), child: _channelSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 165), child: _longPressSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 180), child: _swipeSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 190), child: _themeSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 190), child: _logSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 240), child: _aboutSection()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() => Row(
        children: [
          // 设置界面左上角：返回按钮，保留液态玻璃动效
          GlassCard(
            radius: 18,
            blur: 14,
            padding: EdgeInsets.all(9),
            onTap: () => Navigator.of(context).pop(),
            child: Icon(Icons.arrow_back_ios_new_rounded,
                size: 16, color: context.fg(1)),
          ),
          SizedBox(width: 12),
          Text('设置',
              style: TextStyle(
                  fontSize: 16, color: context.fg(0.8))),
        ],
      );

  Widget _thresholdSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('识别阈值'),
          GlassCard(
            radius: 22,
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('日程判定阈值',
                        style: TextStyle(fontSize: 15, color: context.fg(1))),
                    Spacer(),
                    Text(_threshold.toStringAsFixed(2),
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0A84FF))),
                  ],
                ),
                Slider(
                  value: _threshold,
                  min: 0.5,
                  max: 0.95,
                  divisions: 9,
                  onChanged: (v) => setState(() => _threshold = v),
                ),
                Text(
                  'Tier2 本地模型「日程」置信度 ≥ 阈值即判定为日程，并立即触发大模型分析。默认 0.70，与 sce.py 一致。',
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: context.fg(0.6)),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _permissionSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('通知权限'),
          GlassCard(
            radius: 22,
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('开启通知使用权',
                    style: TextStyle(fontSize: 15, color: context.fg(1))),
                SizedBox(height: 6),
                Text('读取通知用于本地识别，数据不出设备（仅对确认日程调用大模型）。',
                    style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: context.fg(0.6))),
                SizedBox(height: 14),
                _actionButton('去授权', () async {
                  try {
                    await _bridge.openNotificationAccessSettings();
                  } catch (_) {}
                }),
              ],
            ),
          ),
        ],
      );

  /// 消息保障：自启动 / 关联启动 / 后台白名单（保证后台通知不漏）
  Widget _messageGuardSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('消息保障'),
          ListenableBuilder(
            listenable: MessageGuardController.instance,
            builder: (context, _) {
              final guard = MessageGuardController.instance;
              final ready = guard.readyCount;
              final listenerLost =
                  guard.notificationAccess && !guard.listenerConnected;
              final color = listenerLost
                  ? Color(0xFFFF6B6B)
                  : (guard.allReady ? Color(0xFF00C2A8) : Color(0xFFFF9F0A));
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.shield_outlined,
                            size: 18, color: context.fg(0.70)),
                        SizedBox(width: 8),
                        Text('后台保活',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: context.fg(1))),
                        Spacer(),
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                              listenerLost
                                  ? '监听未连接'
                                  : '$ready/${MessageGuardController.totalCount} 已就绪',
                              style: TextStyle(fontSize: 10.5, color: color)),
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      listenerLost
                          ? '通知使用权开着，但系统还没连上监听服务（App 更新后常见）；进消息保障中心会自动重连。'
                          : guard.allReady
                              ? '自启动、关联启动、后台白名单都已开启，重启或清理后台后也不容易漏消息。'
                              : '自启动 / 关联启动 / 后台白名单还没开全；手机清理后台后，时笺可能收不到通知。',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    SizedBox(height: 14),
                    _actionButton('消息保障中心', () async {
                      await Navigator.of(context).push(GlassPageRoute(
                        page: MessageGuardPage(),
                      ));
                      await MessageGuardController.instance.load();
                    }),
                  ],
                ),
              );
            },
          ),
        ],
      );

  Widget _channelSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('大模型渠道'),
          ListenableBuilder(
            listenable: widget.channelRepository,
            builder: (context, _) {
              final active = widget.channelRepository.active;
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.hub_rounded,
                            size: 18, color: context.fg(0.70)),
                        SizedBox(width: 8),
                        Text(
                          active == null
                              ? '未配置渠道'
                              : active.name.isEmpty
                                  ? '未命名渠道'
                                  : active.name,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: context.fg(1)),
                        ),
                        Spacer(),
                        if (active != null)
                          Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: context.fg(0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(active.protocol.label,
                                style: TextStyle(
                                    fontSize: 10.5, color: context.fg(0.70))),
                          ),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      active == null
                          ? '添加 OpenAI / Anthropic / Responses 兼容渠道，用于日程信息提取。'
                          : '当前模型：${active.selectedModel ?? (active.models.isNotEmpty ? active.models.first : "未选择")}',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    SizedBox(height: 14),
                    _actionButton('管理渠道', () {
                      Navigator.of(context).push(GlassPageRoute(
                        page: LlmChannelsPage(
                            repository: widget.channelRepository),
                      ));
                    }),
                  ],
                ),
              );
            },
          ),
        ],
      );

  Widget _longPressSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('长按菜单'),
          ListenableBuilder(
            listenable: AppSettings.instance,
            builder: (context, _) {
              final persist = AppSettings.instance.longPressMenuPersist;
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('松手后菜单',
                        style: TextStyle(fontSize: 15, color: context.fg(1))),
                    SizedBox(height: 6),
                    Text(
                      persist
                          ? '当前：保留菜单，点击菜单项触发'
                          : '当前：滑过选项高亮，松手即选中并消失',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        _choice(persist, '松手保留', () {
                          AppSettings.instance.setLongPressMenuPersist(true);
                        }),
                        SizedBox(width: 10),
                        _choice(!persist, '松手消失', () {
                          AppSettings.instance.setLongPressMenuPersist(false);
                        }),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      );

  /// 滑动操作：默认右滑标记完成、左滑删除；可整体对调（SQLite 持久化，即时生效）
  Widget _swipeSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('滑动操作'),
          ListenableBuilder(
            listenable: AppSettings.instance,
            builder: (context, _) {
              final swap = AppSettings.instance.swipeSwap;
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('滑动方向',
                        style: TextStyle(fontSize: 15, color: context.fg(1))),
                    SizedBox(height: 6),
                    Text(
                      swap
                          ? '当前：左滑标记完成，右滑删除'
                          : '当前：右滑标记完成，左滑删除',
                      style: TextStyle(
                          fontSize: 12.5, height: 1.5, color: context.fg(0.6)),
                    ),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        _choice(!swap, '右滑完成', () {
                          AppSettings.instance.setSwipeSwap(false);
                        }),
                        SizedBox(width: 10),
                        _choice(swap, '左滑完成', () {
                          AppSettings.instance.setSwipeSwap(true);
                        }),
                      ],
                    ),
                    SizedBox(height: 10),
                    Text(
                      '对调只影响列表卡片的滑动操作；长按菜单里的删除不受影响。',
                      style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: context.fg(0.45)),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      );

  /// 外观：浅色 / 深色 / 跟随系统（持久化，切换即时生效）
  Widget _themeSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('外观'),
          ListenableBuilder(
            listenable: AppSettings.instance,
            builder: (context, _) {
              final mode = AppSettings.instance.themeMode;
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('主题',
                        style: TextStyle(fontSize: 15, color: context.fg(1))),
                    SizedBox(height: 6),
                    Text(
                      mode == 'light'
                          ? '当前：浅色（晨雾蓝灰背景）'
                          : mode == 'dark'
                              ? '当前：深色（深空蓝紫背景）'
                              : '当前：跟随系统深浅色自动切换',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        _choice(mode == 'light', '浅色', () {
                          AppSettings.instance.setThemeMode('light');
                        }),
                        SizedBox(width: 10),
                        _choice(mode == 'dark', '深色', () {
                          AppSettings.instance.setThemeMode('dark');
                        }),
                        SizedBox(width: 10),
                        _choice(mode == 'system', '跟随系统', () {
                          AppSettings.instance.setThemeMode('system');
                        }),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      );

  Widget _choice(bool selected, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? Color(0x220A84FF)
                : context.fg(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected
                    ? Color(0xFF0A84FF)
                    : context.fg(0.15)),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight:
                      selected ? FontWeight.w600 : FontWeight.w400,
                  color: context.fg(1))),
        ),
      );

  Widget _logSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('日志'),
          ListenableBuilder(
            listenable: ActivityLog.instance,
            builder: (context, _) {
              final log = ActivityLog.instance;
              final latest = log.entries.take(2).toList();
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.article_outlined,
                            size: 18, color: context.fg(0.70)),
                        SizedBox(width: 8),
                        Text('运行与消息日志',
                            style: TextStyle(fontSize: 15, color: context.fg(1))),
                        Spacer(),
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: log.engineState == '运行中'
                                ? Color(0x2200C2A8)
                                : Color(0x22FF6B6B),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(log.engineState,
                              style: TextStyle(
                                  fontSize: 10.5, color: context.fg(1))),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    Text(
                      '通知权限 ${_access ? "已开启" : "未开启"} · 收到 ${log.received} · 判为日程 ${log.detected} · 已添加 ${log.extracted} · 失败 ${log.failed}',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    if (log.lastEventAt != null)
                      Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          '最近事件 ${log.lastEventAt.toString().substring(11, 19)}',
                          style: TextStyle(
                              fontSize: 11.5,
                              color: context.fg(0.45)),
                        ),
                      ),
                    if (latest.isEmpty)
                      Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text('还没有消息。收到通知或在主页输入消息后会显示在这里。',
                            style: TextStyle(
                                fontSize: 12,
                                color: context.fg(0.45))),
                      ),
                    for (final e in latest)
                      Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Row(
                          children: [
                            Text(e.time.toString().substring(11, 19),
                                style: TextStyle(
                                    fontSize: 11,
                                    color: context.fg(0.45))),
                            SizedBox(width: 8),
                            Text(e.stage,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: e.tone == LogTone.good
                                        ? Color(0xFF00C2A8)
                                        : e.tone == LogTone.bad
                                            ? Color(0xFFFF6B6B)
                                            : context.fg(0.70))),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                e.message,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: context.fg(0.6)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    SizedBox(height: 14),
                    _actionButton('查看日志', () {
                      Navigator.of(context).push(GlassPageRoute(
                        page: LogPage(
                          repository: widget.repository,
                          channelRepository: widget.channelRepository,
                          pipeline: widget.pipeline,
                        ),
                      ));
                    }),
                  ],
                ),
              );
            },
          ),
        ],
      );

  Widget _aboutSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('关于'),
          GlassCard(
            radius: 22,
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kv('应用名称', AppConstants.appName),
                _kv('本地分类模型', 'structbert-tiny (ONNX)'),
                _kv('模型体积', '33.5 MB'),
                _kv('单条推理延迟', '约 6 ms (CPU)'),
                _kv('版本', AppConstants.appVersion),
              ],
            ),
          ),
        ],
      );

  Widget _sectionTitle(String s) => Padding(
        padding: EdgeInsets.only(left: 6, bottom: 10),
        child: Text(s,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.fg(0.55))),
      );

  Widget _actionButton(String label, VoidCallback onTap) => GlassCard(
        radius: 14,
        tint: 0.28,
        blur: 10,
        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        onTap: onTap,
        child: Text(label,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: context.fg(1))),
      );

  Widget _kv(String k, String v) => Padding(
        padding: EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Text(k,
                style: TextStyle(
                    fontSize: 13.5, color: context.fg(0.6))),
            Spacer(),
            Text(v, style: TextStyle(fontSize: 13.5, color: context.fg(1))),
          ],
        ),
      );
}
