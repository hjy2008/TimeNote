import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/animations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_glass.dart';
import '../../services/background/notification_bridge.dart';

/// 首次打开时的「使用指引」：4 页横向引导。
///
/// - 第 1 页：时笺做什么（读通知 → 本地判断 → 大模型提取 → 卡片）；
/// - 第 2 页：必做——打开「通知使用权」（核心权限，没有它读不到通知）；
/// - 第 3 页：建议——消息保障 / 后台常驻（防后台被杀、通知断掉）；
/// - 第 4 页：日常手势与入口，点「开始使用」进入主页。
///
/// 首次启动由 [onFinished] 记录「已看过」；设置页「重新查看使用指引」时
/// 传 `fromSettings: true`，顶部按钮变成「关闭」，最后一页按钮变成「完成」。
class GuidePage extends StatefulWidget {
  /// 看完 / 跳过时回调（首次启动：写入「已看过」并进主页）
  final VoidCallback? onFinished;

  /// 顶部按钮回调；为空时等同 [onFinished]（设置页重看时传 Navigator.pop）
  final VoidCallback? onSkip;

  /// 是否从设置页打开（文案用「关闭 / 完成」，不显示「跳过」）
  final bool fromSettings;

  /// 打开「通知使用权」系统页（测试可注入）
  final Future<void> Function()? openAccess;

  /// 打开「消息保障」页（测试可注入；为空时按钮只做文字引导）
  final VoidCallback? openGuard;

  const GuidePage({
    super.key,
    this.onFinished,
    this.onSkip,
    this.fromSettings = false,
    this.openAccess,
    this.openGuard,
  });

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> {
  final PageController _controller = PageController();
  int _page = 0;

  static const List<_GuideStep> _steps = [
    _GuideStep(
      icon: Icons.auto_awesome_rounded,
      color: Color(0xFF0A84FF),
      title: '通知变成日程',
      subtitle: '不用手动记，时笺帮你把聊天里的约定抓出来',
      bullets: [
        '收到通知 → 端侧模型约 6ms 判断「是不是日程」',
        '确认是日程，才立刻调用大模型提取标题 / 时间 / 地点',
        '提取结果落库成卡片，按天分组显示在主页',
      ],
      footnote: '本地判断先行，只对确认的日程联网，省电省流量。',
    ),
    _GuideStep(
      icon: Icons.notifications_active_rounded,
      color: Color(0xFF00C2A8),
      title: '第一步：打开通知使用权',
      subtitle: '没有这个权限，时笺读不到任何通知',
      bullets: [
        '路径：系统设置 → 通知与状态栏 → 通知使用权 → 时笺',
        '也可以点下面的按钮直接跳到授权页，打开开关即可',
        '授权后回到主页，顶部状态条变绿就说明接通了',
      ],
      footnote: '这个权限由系统管理，卸载 App 后会自动失效，不会长期占着。',
    ),
    _GuideStep(
      icon: Icons.shield_moon_rounded,
      color: Color(0xFFFF9F0A),
      title: '第二步：让它在后台活着',
      subtitle: '后台被系统清理时，通知监听会断，日程就漏了',
      bullets: [
        '「后台常驻」：独立进程的静音常驻通知，从最近任务划掉时笺也不会断（默认开）',
        '「后台白名单」：加入电池优化白名单，系统不冻结它，后台也能重新拉起常驻服务',
        '「自启动 / 关联启动」：重启手机或被「强行停止」后，通知监听自动恢复',
      ],
      footnote: '都在 设置 → 消息保障 里；vivo / 小米等还要在系统设置里允许「自启动」，'
          'vivo 另开「电池 → 后台耗电管理 → 允许后台高耗电」。',
    ),
    _GuideStep(
      icon: Icons.touch_app_rounded,
      color: Color(0xFF6E5BFF),
      title: '日常怎么用',
      subtitle: '几个手势就能完成大部分操作',
      bullets: [
        '右滑卡片 = 标记完成，左滑 = 删除（方向可在设置里对调）',
        '长按卡片：看详情 / 改优先级 / 复制原文 / 删除',
        '左下角是回收站（滑回恢复）；右下角 + 可以手动输入一句话添加',
        '设置里能换外观、配大模型渠道、看日志、检查更新',
      ],
      footnote: '删除的日程先进回收站，可以随时恢复。',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    HapticFeedback.selectionClick();
    if (_page >= _steps.length - 1) {
      widget.onFinished?.call();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _openNotificationAccess() async {
    HapticFeedback.selectionClick();
    try {
      final open = widget.openAccess ??
          NotificationBridge().openNotificationAccessSettings;
      await open();
    } catch (_) {
      // 打不开系统页时留在引导里，第 3 页有文字路径兜底
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _steps.length - 1;
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(context),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _steps.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (context, i) => _stepView(context, _steps[i], i),
                ),
              ),
              _bottomBar(context, last),
            ],
          ),
        ),
      ),
    );
  }

  // ── 顶部：跳过 / 关闭 + 页码 ──

  Widget _topBar(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: SizedBox(
          height: 32,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text('使用指引 ${_page + 1}/${_steps.length}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: context.fg(0.45))),
              Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  key: const ValueKey('guide-skip'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    (widget.onSkip ?? widget.onFinished)?.call();
                  },
                  child: SizedBox(
                    width: 48,
                    height: 32,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(widget.fromSettings ? '关闭' : '跳过',
                          style: TextStyle(
                              fontSize: 13, color: context.fg(0.55))),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  // ── 单页内容 ──

  Widget _stepView(BuildContext context, _GuideStep step, int index) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 18, 26, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideIn(
            child: Center(child: _hero(step.icon, step.color)),
          ),
          const SizedBox(height: 30),
          FadeSlideIn(
            delay: const Duration(milliseconds: 80),
            child: Text(step.title,
                style: TextStyle(
                    fontSize: 25,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                    color: context.fg(1))),
          ),
          const SizedBox(height: 8),
          FadeSlideIn(
            delay: const Duration(milliseconds: 120),
            child: Text(step.subtitle,
                style: TextStyle(
                    fontSize: 13.5, height: 1.5, color: context.fg(0.58))),
          ),
          const SizedBox(height: 22),
          FadeSlideIn(
            delay: const Duration(milliseconds: 160),
            child: GlassCard(
              radius: 22,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final b in step.bullets) _bullet(context, b, step.color),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (index == 1)
            _actionRow(
              context,
              icon: Icons.open_in_new_rounded,
              label: '去打开通知使用权',
              onTap: _openNotificationAccess,
            ),
          if (index == 2 && widget.openGuard != null)
            _actionRow(
              context,
              icon: Icons.shield_outlined,
              label: '打开消息保障',
              onTap: () {
                HapticFeedback.selectionClick();
                widget.openGuard?.call();
              },
            ),
          const SizedBox(height: 14),
          Text(step.footnote,
              style: TextStyle(
                  fontSize: 11.5, height: 1.5, color: context.fg(0.42))),
        ],
      ),
    );
  }

  Widget _hero(IconData icon, Color color) => Container(
        width: 124,
        height: 124,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color, color.withOpacity(0.62)],
          ),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.30),
              blurRadius: 36,
              offset: const Offset(0, 16),
            ),
          ],
        ),
        child: Icon(icon, size: 54, color: Colors.white),
      );

  Widget _bullet(BuildContext context, String text, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Icon(Icons.check_circle_rounded, size: 15, color: color),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 13, height: 1.55, color: context.fg(0.72))),
            ),
          ],
        ),
      );

  Widget _actionRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) =>
      GlassCard(
        radius: 16,
        tint: 0.30,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, size: 17, color: context.fg(0.72)),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: context.fg(0.9))),
            const Spacer(),
            Icon(Icons.chevron_right_rounded, size: 18, color: context.fg(0.4)),
          ],
        ),
      );

  // ── 底部：圆点 + 主按钮 ──

  Widget _bottomBar(BuildContext context, bool last) {
    final accent = Theme.of(context).colorScheme.primary;
    final accentAlt = Theme.of(context).colorScheme.secondary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 8, 26, 22),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _steps.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _page
                        ? accent
                        : context.fg(0.16),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(colors: [accent, accentAlt]),
                boxShadow: [
                  BoxShadow(
                    color: accent.withOpacity(0.32),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('guide-primary'),
                  borderRadius: BorderRadius.circular(18),
                  onTap: _next,
                  child: Center(
                    child: Text(
                      last
                          ? (widget.fromSettings ? '完成' : '开始使用')
                          : '下一步',
                      style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!last)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('左右滑动可切换',
                  style: TextStyle(fontSize: 11, color: context.fg(0.35))),
            ),
        ],
      ),
    );
  }
}

class _GuideStep {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final List<String> bullets;
  final String footnote;
  const _GuideStep({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.bullets,
    required this.footnote,
  });
}
