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

/// 消息保障中心：通知使用权 / 后台白名单 / 自启动 / 关联启动 / 后台常驻
///
/// 自启动与关联启动 Android 没有查询接口，卡片上的「我已开启」用于记录
/// 用户的确认结果（SQLite 持久化）；通知使用权与后台白名单是实时查询的，
/// 后台常驻（独立进程前台服务）的开关与运行状态也是实时的。
class MessageGuardPage extends StatefulWidget {
  final MessageGuardController? controller;

  /// 自动重连后等待系统绑定生效、再刷新状态的时长（测试里设为 0）
  final Duration healDelay;

  const MessageGuardPage({
    super.key,
    this.controller,
    this.healDelay = const Duration(milliseconds: 1200),
  });

  @override
  State<MessageGuardPage> createState() => _MessageGuardPageState();
}

class _MessageGuardPageState extends State<MessageGuardPage>
    with WidgetsBindingObserver {
  late final MessageGuardController _c =
      widget.controller ?? MessageGuardController.instance;

  /// 正在请求系统重绑通知监听（按钮文案用）
  bool _healing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 进页面也做一次自动重连（进 App 时原生 onResume 已经重连过，这里兜底 + 刷新状态）
    _refresh(autoHeal: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置页返回：重新查询（后台白名单 / 监听连接状态变化能立刻反映）
    if (state == AppLifecycleState.resumed) _refresh(autoHeal: true);
  }

  Future<void> _refresh({bool autoHeal = false}) async {
    await _c.load();
    if (!mounted || !autoHeal) return;
    await _healListener();
  }

  /// 已授权但监听没连上（App 更新后常见）：请求原生 requestRebind，
  /// 稍等再重查一次状态。触发时机：进 App（原生 onResume）、进本页、手动点「重新连接」。
  Future<void> _healListener() async {
    if (_healing) return;
    if (!_c.notificationAccess || _c.listenerConnected) return;
    setState(() => _healing = true);
    try {
      await _c.rebindListener();
      await Future<void>.delayed(widget.healDelay);
      if (!mounted) return;
      await _c.load();
    } finally {
      if (mounted) setState(() => _healing = false);
    }
  }

  Future<void> _run(Future<bool> Function() action) async {
    HapticFeedback.selectionClick();
    await action();
  }

  /// 复制原生「监听诊断」文本：自动重连仍失败时，用户可以直接粘贴反馈
  Future<void> _copyDiagnostics() async {
    HapticFeedback.selectionClick();
    final text = await _c.listenerDiagnostics();
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂时拿不到诊断信息，请稍后重试')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('监听诊断已复制，可粘贴反馈')),
    );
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
                  child: _keepAliveTile(context),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 220),
                  child: _autoStartTile(context),
                ),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 250),
                  child: _associateTile(context),
                ),
                const SizedBox(height: 6),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 300),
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
                  _refresh(autoHeal: true);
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
                ? '消息通道已畅通：从最近任务划掉时笺、重启手机后也能继续接收通知。'
                : _c.notificationAccess && !_c.listenerConnected
                    ? (_c.listenerState == 'needsUser'
                        ? '通知使用权已授权，但系统一直拒绝自动重绑。点「重新连接」再试一次，'
                            '或到系统设置把「通知使用权」关掉再打开（一般一次就恢复）。'
                        : '通知使用权已授权，但监听服务还没连上（App 更新后常见）。'
                            '已自动重连 ${_c.listenerHealAttempts} 次，正在等待系统响应。')
                    : '还有 $missing 项没开。后台被冻结或手机重启后，时笺可能收不到通知。',
            style: TextStyle(
                fontSize: 12.5, height: 1.5, color: context.fg(0.6)),
          ),
        ],
      ),
    );
  }

  // ── 四张开关卡片 ──

  Widget _notificationTile(BuildContext context) {
    final access = _c.notificationAccess;
    final ready = access && _c.listenerConnected;
    final tone = !access ? _Tone.bad : (ready ? _Tone.good : _Tone.warn);
    final status = !access ? '未开启' : (ready ? '已开启' : '未连接');
    final subtitle = !access
        ? '读取其他 App 的通知内容，时笺的核心权限'
        : ready
            ? '读取其他 App 的通知内容，时笺的核心权限'
            : _c.listenerState == 'needsUser'
                ? '已授权，但系统一直拒绝自动重绑；手动关开一次通知使用权通常能恢复'
                : '已授权，但系统还没把监听服务连上（App 更新后常见），正在自动重连';
    final Widget action;
    if (!access) {
      action = _action(context, '去授权', () => _run(_c.openNotificationAccess));
    } else if (!ready) {
      action = _action(
        context,
        _healing ? '正在重连…' : '重新连接',
        () async {
          HapticFeedback.selectionClick();
          await _healListener();
        },
      );
    } else {
      action = _doneRow(context, '监听服务已连接');
    }
    return _tile(
      context,
      icon: Icons.notifications_active_rounded,
      title: '通知使用权',
      subtitle: subtitle,
      tone: tone,
      status: status,
      action: action,
      extra: access && !ready
          ? Wrap(
              spacing: 14,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _link(
                  context,
                  key: const ValueKey('guard-notification-settings'),
                  label: '去系统设置',
                  onTap: () => _run(_c.openNotificationAccess),
                ),
                _link(
                  context,
                  key: const ValueKey('guard-listener-diag'),
                  label: '复制诊断',
                  onTap: _copyDiagnostics,
                ),
              ],
            )
          : null,
    );
  }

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

  /// 后台常驻：App 自己的前台服务（常驻静音通知），运行在 :keepalive 独立进程。
  /// 2.14.0 的关键修复：从最近任务划掉时笺只杀主界面进程，常驻服务、常驻通知
  /// 和通知监听巡检都不受影响——「划掉后台通知就消失」的问题不再出现。
  Widget _keepAliveTile(BuildContext context) {
    final enabled = _c.keepAliveEnabled;
    final running = _c.keepAliveRunning;
    final subtitle = enabled
        ? (running
            ? '独立进程常驻一条静音通知：从最近任务划掉时笺，通知监听也不会断'
            : '已开启，但常驻服务还没跑起来（刚被 ROM 清理 / 刚打开尚未生效）；点「重新开启」再试')
        : '关掉后不占通知栏，但清理后台或系统回收后，通知监听可能断掉';
    return _tile(
      context,
      icon: running ? Icons.push_pin_rounded : Icons.push_pin_outlined,
      title: '后台常驻',
      subtitle: subtitle,
      tone: enabled ? (running ? _Tone.good : _Tone.warn) : _Tone.warn,
      status: enabled ? (running ? '常驻中' : '未运行') : '未常驻',
      action: _action(
        context,
        enabled ? '关闭后台常驻' : '开启后台常驻',
        () async {
          HapticFeedback.selectionClick();
          await _c.setKeepAliveEnabled(!enabled);
          if (!enabled) {
            // 原生是 startForegroundService 异步拉起服务：等它真正跑起来再刷新状态
            await Future<void>.delayed(const Duration(milliseconds: 350));
          }
          await _c.load();
        },
      ),
      extra: enabled && !running
          ? _link(
              context,
              key: const ValueKey('guard-keepalive-retry'),
              label: '重新开启',
              onTap: () async {
                HapticFeedback.lightImpact();
                await _c.setKeepAliveEnabled(true);
                await Future<void>.delayed(const Duration(milliseconds: 350));
                await _c.load();
              },
            )
          : null,
    );
  }

  Widget _autoStartTile(BuildContext context) {
    final confirmed = _c.autoStartConfirmed;
    return _tile(
      context,
      icon: Icons.restart_alt_rounded,
      title: '自启动',
      subtitle: '手机重启后自动恢复常驻服务和通知监听（需在系统里允许）',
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
            _hintLine(context, '后台白名单',
                '系统不会为了省电把时笺冻结，也让 Android 12+ 允许后台重新拉起常驻服务。'),
            _hintLine(context, '后台常驻',
                '独立进程的静音常驻通知，最抗「清理后台」；划掉最近任务也不受影响，'
                '通知被清掉后进 App 或巡检会自动补回。'),
            _hintLine(context, '划掉后台',
                '「划掉最近任务」只关界面，常驻通知和通知监听继续跑；被「强行停止」后打开 App 即恢复。'),
            _hintLine(context, '自启动 / 关联启动',
                '重启手机或被清理后，靠开机广播、JobScheduler 和 15 分钟巡检自动恢复。'),
            _hintLine(context, 'App 更新后',
                '进入 App 或本页时会自动请求系统重连；仍不行就把通知使用权关掉再打开。'),
            const SizedBox(height: 10),
            Text(
              '系统不提供自启动 / 关联启动的查询接口，这两项由你自己确认；后台白名单与监听连接是实时检测的。',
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
