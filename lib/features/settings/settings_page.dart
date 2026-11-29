import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_settings.dart';
import '../../core/constants.dart';
import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../core/theme/tag_icon.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../data/models/llm_channel.dart';
import '../../services/background/message_guard.dart';
import '../../services/background/notification_bridge.dart';
import '../../services/background/notification_pipeline.dart';
import '../../services/logging/activity_log.dart';
import '../../services/notifications/schedule_notifier.dart';
import '../../services/update/apk_installer.dart';
import '../../services/update/update_service.dart';
import '../onboarding/guide_page.dart';
import 'llm_channels_page.dart';
import 'log_page.dart';
import 'message_guard_page.dart';
import 'tag_settings_page.dart';
import 'update_dialog.dart';
import '../onboarding/privacy_policy_page.dart';
import 'widgets/about_link_row.dart';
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

class _SettingsPageState extends State<SettingsPage> with WidgetsBindingObserver {
  double _threshold = AppConstants.scheduleThreshold;
  final _bridge = NotificationBridge();
  bool _access = false;

  /// 「发送通知」权限（Android 13+ 的 POST_NOTIFICATIONS）
  bool _postPermission = true;
  bool _postPermissionKnown = false;

  /// 是否刚发过测试通知（卡片里给一行提示）
  bool _testNotificationSent = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissions();
    // 消息保障摘要：进设置页时顺手刷新（后台白名单可能刚从系统里改过）
    MessageGuardController.instance.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置 / 权限弹窗回来：重新查一遍授权状态
    if (state == AppLifecycleState.resumed) _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final access = await _bridge.isNotificationAccessEnabled();
    final post = await _bridge.hasPostNotificationPermission();
    if (!mounted) return;
    setState(() {
      _access = access;
      _postPermission = post;
      _postPermissionKnown = true;
    });
  }

  Future<void> _requestPostPermission() async {
    final granted = await _bridge.requestPostNotificationPermission();
    if (!mounted) return;
    setState(() {
      _postPermission = granted;
      _postPermissionKnown = true;
    });
  }

  Future<void> _sendTestNotification() async {
    final shown = await ScheduleNotifier.instance.notifyTest();
    if (!mounted) return;
    setState(() => _testNotificationSent = shown);
    if (!shown) await _refreshPermissions();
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
              FadeSlideIn(delay: Duration(milliseconds: 20), child: _defaultFilterSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 30), child: _tagSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 40), child: _themeSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 50), child: _thresholdSection()),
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
              FadeSlideIn(delay: Duration(milliseconds: 190), child: _logSection()),
              SizedBox(height: 18),
              FadeSlideIn(delay: Duration(milliseconds: 215), child: _updateSection()),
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

  /// 默认筛选：日程页（全部 / 未完成 / 已完成）默认选中项，并把它排在最前
  Widget _defaultFilterSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('默认筛选'),
          ListenableBuilder(
            listenable: AppSettings.instance,
            builder: (context, _) {
              final f = AppSettings.instance.defaultFilter;
              String label(String v) => switch (v) {
                    'undone' => '未完成',
                    'done' => '已完成',
                    _ => '全部',
                  };
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('打开日程时默认看',
                        style: TextStyle(fontSize: 15, color: context.fg(1))),
                    SizedBox(height: 6),
                    Text(
                      '当前：${label(f)}；日程页会把这一项排在最前面并默认选中。',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        _choice(f == 'all', '全部', () {
                          AppSettings.instance.setDefaultFilter('all');
                        }),
                        SizedBox(width: 10),
                        _choice(f == 'undone', '未完成', () {
                          AppSettings.instance.setDefaultFilter('undone');
                        }),
                        SizedBox(width: 10),
                        _choice(f == 'done', '已完成', () {
                          AppSettings.instance.setDefaultFilter('done');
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

  /// 标签：默认标签展示 + 「标签设置」入口（自定义名称 / 颜色 / 图标 / 增删）
  Widget _tagSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('标签'),
          ListenableBuilder(
            listenable: AppSettings.instance,
            builder: (context, _) {
              final settings = AppSettings.instance;
              final def = settings.tagFor(settings.defaultTagId);
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.sell_outlined,
                            size: 18, color: context.fg(0.70)),
                        SizedBox(width: 8),
                        Text('日程标签',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: context.fg(1))),
                        Spacer(),
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: context.fg(0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('${settings.tags.length} 个',
                              style: TextStyle(
                                  fontSize: 10.5, color: context.fg(0.70))),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    Row(
                      children: [
                        TagIcon(tag: def, size: 16),
                        SizedBox(width: 6),
                        Text('默认：${def.name}',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(def.color))),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      '新识别的日程使用默认标签；可自定义名称、颜色、图标（内置图标或自己的图片）。长按日程卡片可快速切换标签。',
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.fg(0.6)),
                    ),
                    SizedBox(height: 14),
                    _actionButton('标签设置', () async {
                      await Navigator.of(context).push(GlassPageRoute(
                        page: TagSettingsPage(repository: widget.repository),
                      ));
                    }),
                  ],
                ),
              );
            },
          ),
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
          SizedBox(height: 12),
          // 「发送通知」：Android 13+ 需要单独申请，否则「成功添加日程 / 提取失败」提醒发不出去
          GlassCard(
            radius: 22,
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('发送通知',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: context.fg(1))),
                    Spacer(),
                    if (_postPermissionKnown)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: (_postPermission
                                  ? const Color(0xFF00C2A8)
                                  : const Color(0xFFFF9F0A))
                              .withOpacity(0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _postPermission ? '已开启' : '未开启',
                          style: TextStyle(
                              fontSize: 10.5,
                              color: _postPermission
                                  ? const Color(0xFF00C2A8)
                                  : const Color(0xFFFF9F0A)),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 6),
                Text(
                  '「成功添加日程」「日程提取失败」提醒需要它；Android 13 及以上要单独申请。',
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: context.fg(0.6)),
                ),
                if (!_postPermission) ...[
                  SizedBox(height: 14),
                  _actionButton('申请通知权限', _requestPostPermission),
                ] else ...[
                  SizedBox(height: 14),
                  _actionButton('发送测试通知', _sendTestNotification),
                  if (_testNotificationSent)
                    Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        '已发送测试通知：应能听到提示音、看到蓝紫渐变的新图标；没声音先检查手机是否静音/勿扰。',
                        style: TextStyle(
                            fontSize: 11.5,
                            height: 1.5,
                            color: context.fg(0.5)),
                      ),
                    ),
                ],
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
                              ? '保活项都已就绪：从最近任务划掉时笺、重启手机后也能继续接收通知。'
                              : '还有几项没开全；清理后台或重启手机后，时笺可能收不到通知。',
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

  /// 软件更新：当前状态、手动检查入口（自动检查是固定行为，不设开关）
  Widget _updateSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('软件更新'),
          ListenableBuilder(
            listenable: UpdateService.instance,
            builder: (context, _) {
              final svc = UpdateService.instance;
              final tone = switch (svc.phase) {
                UpdatePhase.checking => const Color(0xFF0A84FF),
                UpdatePhase.upToDate => const Color(0xFF00C2A8),
                UpdatePhase.available => const Color(0xFFFF9F0A),
                UpdatePhase.downloading => const Color(0xFF0A84FF),
                UpdatePhase.downloaded => const Color(0xFFFF9F0A),
                UpdatePhase.failed => const Color(0xFFFF6B6B),
                UpdatePhase.idle => context.fg(0.35),
              };
              final status = switch (svc.phase) {
                UpdatePhase.checking => '正在检查更新…',
                UpdatePhase.upToDate =>
                  '已是最新版本 ${AppConstants.appVersion}',
                UpdatePhase.available =>
                  '发现新版本 ${svc.release?.version ?? ''}',
                UpdatePhase.downloading =>
                  '正在下载 ${(svc.progress * 100).toStringAsFixed(0)}%',
                UpdatePhase.downloaded => '新版本已下载，待安装',
                UpdatePhase.failed => svc.message ?? '检查失败',
                UpdatePhase.idle => '当前版本 ${AppConstants.appVersion}',
              };
              return GlassCard(
                radius: 22,
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.system_update_alt_rounded,
                            size: 18, color: context.fg(0.70)),
                        SizedBox(width: 8),
                        Text('版本 ${AppConstants.appVersion}',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: context.fg(1))),
                        Spacer(),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: tone,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(status,
                        style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: context.fg(0.6))),
                    SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.bolt_rounded,
                            size: 15, color: context.fg(0.5)),
                        SizedBox(width: 6),
                        Text('每次启动自动检查更新',
                            style: TextStyle(
                                fontSize: 14, color: context.fg(0.9))),
                      ],
                    ),
                    SizedBox(height: 14),
                    _actionButton(
                      svc.phase == UpdatePhase.downloading
                          ? '查看下载进度'
                          : svc.hasUpdate
                              ? '去更新'
                              : '检查更新',
                      () => showUpdateDialog(context),
                    ),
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
                SizedBox(height: 4),
                // GitHub 仓库地址：点按用浏览器打开（只展示 owner/repo）
                AboutLinkRow(
                  label: 'GitHub 地址',
                  value: AppConstants.githubRepo,
                  icon: Icons.open_in_new_rounded,
                  onTap: () => ApkInstaller.openUrl(AppConstants.repoPage),
                ),
                SizedBox(height: 4),
                // 意见反馈：点按自动跳到邮件 App 的写邮件界面
                AboutLinkRow(
                  label: '意见反馈',
                  value: AppConstants.feedbackEmail,
                  icon: Icons.mail_outline_rounded,
                  onTap: _sendFeedback,
                ),
                // 隐私政策：首次启动会强制展示，这里可随时重看
                AboutLinkRow(
                  label: '隐私政策',
                  value: '数据怎么处理',
                  icon: Icons.privacy_tip_rounded,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).push(GlassPageRoute(
                      page: const PrivacyPolicyPage(firstRun: false),
                    ));
                  },
                ),
                // 使用指引：首次启动会自动展示，这里可随时重看
                AboutLinkRow(
                  label: '使用指引',
                  value: '功能与手势说明',
                  icon: Icons.menu_book_rounded,
                  onTap: _openGuide,
                ),
              ],
            ),
          ),
        ],
      );

  /// 重看首次启动的使用指引（独立路由，看完/关闭都回设置页）
  Future<void> _openGuide() async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(GlassPageRoute(
      page: GuidePage(
        fromSettings: true,
        onSkip: () => Navigator.of(context).pop(),
        onFinished: () => Navigator.of(context).pop(),
        openGuard: () => Navigator.of(context).push(
          GlassPageRoute(page: MessageGuardPage()),
        ),
      ),
    ));
  }

  /// 意见反馈：拉起邮件 App 写邮件界面（收件人 + 标题已填好）
  Future<void> _sendFeedback() async {
    final ok = await ApkInstaller.sendEmail(
      to: AppConstants.feedbackEmail,
      subject: AppConstants.feedbackSubject,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('没有找到可用的邮件 App，可手动发送到 ${AppConstants.feedbackEmail}'),
        ),
      );
    }
  }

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
