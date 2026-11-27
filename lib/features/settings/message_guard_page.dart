import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_glass.dart';
import '../../services/background/message_guard.dart';

const _green = Color(0xFF00C2A8);
const _amber = Color(0xFFFF9F0A);
const _red = Color(0xFFFF6B6B);
const _blue = Color(0xFF0A84FF);

enum _Tone { good, warn, bad }

Color _toneColor(_Tone tone) => switch (tone) {
      _Tone.good => _green,
      _Tone.warn => _amber,
      _Tone.bad => _red,
    };

/// 消息保障中心：通知使用权 / 后台白名单 / 自启动 / 关联启动
///
/// 自启动与关联启动 Android 没有查询接口，卡片上的「我已开启」用于记录
/// 用户的确认结果（SQLite 持久化）；通知使用权与后台白名单是实时查询的。
class MessageGuardPage extends StatefulWidget {
  final MessageGuardController? controller;

  const MessageGuardPage({super.key, this.controller});

  @override
  State<MessageGuardPage> createState() => _MessageGuardPageState();
}

class _MessageGuardPageState extends State<MessageGuardPage>
    with WidgetsBindingObserver {
  late final MessageGuardController _c =
      widget.controller ?? MessageGuardController.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置页返回：重新查询（后台白名单变化能立刻反映）
    if (state == AppLifecycleState.resumed) _c.load();
  }

  Future<void> _run(Future<bool> Function() action) async {
    HapticFeedback.selectionClick();
    await action();
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                FadeSlideIn(child: _topBar(context)),
                const SizedBox(height: 20),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 40),
                  child: _summaryCard(context),
                ),
                const SizedBox(height: 18),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 70),
                  child: _sectionTitle('系统开关'),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 100),
                  child: _notificationTile(context),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 140),
                  child: _batteryTile(context),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 180),
                  child: _autoStartTile(context),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 220),
                  child: _associateTile(context),
                ),
                const SizedBox(height: 6),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 260),
                  child: _hintCard(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── 顶部 ──

  Widget _topBar(BuildContext context) => Row(
        children: [
          GlassCard(
            radius: 18,
            blur: 14,
            padding: const EdgeInsets.all(9),
            onTap: () => Navigator.of(context).pop(),
            child: Icon(Icons.arrow_back_ios_new_rounded,
                size: 16, color: context.fg(1)),
          ),
          const SizedBox(width: 12),
          Text('消息保障',
              style: TextStyle(fontSize: 16, color: context.fg(0.8))),
        ],
      );

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 10),
        child: Text(text,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.fg(0.55))),
      );

  // ── 进度摘要 ──

  Widget _summaryCard(BuildContext context) {
    final ready = _c.readyCount;
    final total = MessageGuardController.totalCount;
    final allReady = _c.allReady;
    final color = allReady ? _green : _amber;
    final missing = total - ready;
    return GlassCard(
      radius: 26,
      tint: 0.28,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(allReady ? Icons.verified_user_rounded : Icons.shield_outlined,
                  size: 22, color: color),
              const SizedBox(width: 10),
              Text('消息保障 $ready/$total',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.fg(1))),
              const Spacer(),
              GestureDetector(
                key: const ValueKey('guard-refresh'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _c.load();
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.refresh_rounded,
                      size: 19, color: context.fg(0.6)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TweenAnimationBuilder<double>(
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            tween: Tween<double>(begin: 0, end: ready / total),
            builder: (context, value, _) => SizedBox(
              height: 6,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: context.fg(0.10)),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: value,
                      child: ColoredBox(color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            allReady
                ? '消息通道已畅通：重启手机或清理后台后，也能继续接收通知。'
                : '还有 $missing 项没开。后台被冻结或手机重启后，时笺可能收不到通知。',
            style: TextStyle(
                fontSize: 12.5, height: 1.5, color: context.fg(0.6)),
          ),
        ],
      ),
    );
  }

  // ── 四张开关卡片 ──

  Widget _notificationTile(BuildContext context) => _tile(
        context,
        icon: Icons.notifications_active_rounded,
        title: '通知使用权',
        subtitle: '读取其他 App 的通知内容，时笺的核心权限',
        tone: _c.notificationAccess ? _Tone.good : _Tone.bad,
        status: _c.notificationAccess ? '已开启' : '未开启',
        action: _action(context, '去授权', () => _run(_c.openNotificationAccess)),
      );

  Widget _batteryTile(BuildContext context) => _tile(
        context,
        icon: Icons.battery_saver_rounded,
        title: '后台白名单',
        subtitle: '加入电池优化白名单，避免后台被系统冻结',
        tone: _c.batteryWhitelisted ? _Tone.good : _Tone.bad,
        status: _c.batteryWhitelisted ? '已加入' : '未加入',
        action: _c.batteryWhitelisted
            ? _doneRow(context, '已加入白名单')
            : _action(
                context, '加入白名单', () => _run(_c.requestBatteryWhitelist)),
      );

  Widget _autoStartTile(BuildContext context) {
    final confirmed = _c.autoStartConfirmed;
    return _tile(
      context,
      icon: Icons.restart_alt_rounded,
      title: '自启动',
      subtitle: '手机重启后自动恢复通知监听',
      tone: confirmed ? _Tone.good : _Tone.warn,
      status: confirmed ? '已确认' : '待确认',
      action: _action(context, '去开启', () => _run(_c.openAutoStart)),
      extra: _link(
        context,
        key: const ValueKey('guard-autostart-confirm'),
        label: confirmed ? '撤销确认' : '我已开启',
        onTap: () async {
          HapticFeedback.lightImpact();
          await _c.setAutoStartConfirmed(!confirmed);
        },
      ),
    );
  }

  Widget _associateTile(BuildContext context) {
    final confirmed = _c.associateStartConfirmed;
    return _tile(
      context,
      icon: Icons.link_rounded,
      title: '关联启动',
      subtitle: '允许系统 / 其他应用拉起时笺，降低被冻结概率',
      tone: confirmed ? _Tone.good : _Tone.warn,
      status: confirmed ? '已确认' : '待确认',
      action: _action(context, '去开启', () => _run(_c.openAssociateStart)),
      extra: _link(
        context,
        key: const ValueKey('guard-associate-confirm'),
        label: confirmed ? '撤销确认' : '我已开启',
        onTap: () async {
          HapticFeedback.lightImpact();
          await _c.setAssociateStartConfirmed(!confirmed);
        },
      ),
    );
  }

  // ── 通用卡片 / 小部件 ──

  Widget _tile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required _Tone tone,
    required String status,
    required Widget action,
    Widget? extra,
  }) {
    final color = _toneColor(tone);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 19, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: context.fg(1))),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: TextStyle(
                              fontSize: 11.5,
                              height: 1.4,
                              color: context.fg(0.55))),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _statusChip(status, color),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [action, if (extra != null) extra],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withOpacity(0.14),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );

  Widget _action(BuildContext context, String label, VoidCallback onTap) =>
      GlassCard(
        radius: 14,
        tint: 0.28,
        blur: 10,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        onTap: onTap,
        child: Text(label,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.fg(1))),
      );

  Widget _link(
    BuildContext context, {
    required Key key,
    required String label,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Text(label,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _blue)),
        ),
      );

  Widget _doneRow(BuildContext context, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_rounded, size: 15, color: _green),
          const SizedBox(width: 5),
          Text(label,
              style: TextStyle(fontSize: 12.5, color: context.fg(0.6))),
        ],
      );

  // ── 底部说明 ──

  Widget _hintCard(BuildContext context) => GlassCard(
        radius: 22,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 16, color: context.fg(0.55)),
                const SizedBox(width: 6),
                Text('这些开关分别管什么',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.fg(0.75))),
              ],
            ),
            const SizedBox(height: 10),
            _hintLine(context, '通知使用权', '没有它，时笺读不到任何通知。'),
            _hintLine(context, '后台白名单', '系统不会为了省电把时笺冻结。'),
            _hintLine(context, '自启动 / 关联启动', '重启或清理后台后，通知监听能自动恢复。'),
            const SizedBox(height: 10),
            Text(
              '系统不提供自启动 / 关联启动的查询接口，这两项由你自己确认；后台白名单是实时检测的。',
              style: TextStyle(
                  fontSize: 11.5, height: 1.5, color: context.fg(0.5)),
            ),
            if (_c.manufacturer.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_c.vendorHint,
                  style: TextStyle(
                      fontSize: 11.5,
                      height: 1.5,
                      color: _blue.withOpacity(0.9))),
            ],
          ],
        ),
      );

  Widget _hintLine(BuildContext context, String label, String text) => Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
              text: '• $label：',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: context.fg(0.72)),
            ),
            TextSpan(
                text: text, style: TextStyle(color: context.fg(0.58))),
          ]),
          style: const TextStyle(fontSize: 12, height: 1.5),
        ),
      );
}
