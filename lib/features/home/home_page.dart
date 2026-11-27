import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/app_settings.dart';
import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../services/background/notification_pipeline.dart';
import '../detail/detail_page.dart';
import '../settings/settings_page.dart';
import 'widgets/schedule_card.dart';
import '../../core/theme/app_theme.dart';

/// 主页：时间线（按天分组、新→旧排序；错峰入场动画 + 平滑转场）
class HomePage extends StatefulWidget {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  final NotificationPipeline? pipeline;
  HomePage({
    super.key,
    required this.repository,
    required this.channelRepository,
    this.pipeline,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final GlobalKey _fabKey = GlobalKey();
  bool _sheetOpen = false;

  /// 完成状态过滤：all / undone / done
  String _filter = 'all';

  ScheduleRepository get repository => widget.repository;
  ChannelRepository get channelRepository => widget.channelRepository;
  NotificationPipeline? get pipeline => widget.pipeline;

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            // 同时监听设置：滑动方向对调后立刻作用到已挂载的列表卡片
            listenable: Listenable.merge([repository, AppSettings.instance]),
            builder: (context, _) {
              final all = repository.items;
              final items = switch (_filter) {
                'done' => all.where((e) => e.completed).toList(),
                'undone' => all.where((e) => !e.completed).toList(),
                _ => all,
              };
              return CustomScrollView(
                physics: BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: FadeSlideIn(
                      offsetY: 12,
                      child: _buildHeader(context, items.length),
                    ),
                  ),
                  if (all.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: FadeSlideIn(delay: Duration(milliseconds: 80), child: _buildEmpty(context)),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 120),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          _buildFilterBar(context, all),
                          SizedBox(height: 12),
                          if (items.isEmpty)
                            Padding(
                              padding: EdgeInsets.only(top: 40),
                              child: Center(
                                child: Text(
                                  _filter == 'done'
                                      ? '还没有已完成的日程'
                                      : '没有未完成的日程',
                                  style: TextStyle(
                                      fontSize: 13, color: context.fg(0.5)),
                                ),
                              ),
                            )
                          else
                            ..._buildGroups(context, items),
                        ]),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        // 输入面板展开期间隐藏新建按钮（面板就是从它长出来的）
        floatingActionButton:
            _sheetOpen ? null : _glassFab(context),
      ),
    );
  }

  /// 过滤条：全部 / 未完成 / 已完成
  Widget _buildFilterBar(BuildContext context, List<ScheduleItem> all) {
    final done = all.where((e) => e.completed).length;
    final undone = all.length - done;
    Widget pill(String key, String label, int count) {
      final selected = _filter == key;
      return GestureDetector(
        onTap: () => setState(() => _filter = key),
        child: AnimatedContainer(
          duration: Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? Color(0xFF0A84FF).withOpacity(0.16)
                : context.fg(0.06),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: selected
                    ? Color(0xFF0A84FF)
                    : context.fg(0.12)),
          ),
          child: Text('$label $count',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight:
                      selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected
                      ? Color(0xFF0A84FF)
                      : context.fg(0.65))),
        ),
      );
    }

    return Row(
      children: [
        pill('all', '全部', all.length),
        SizedBox(width: 8),
        pill('undone', '未完成', undone),
        SizedBox(width: 8),
        pill('done', '已完成', done),
      ],
    );
  }

  /// 距今天最近的日程置顶；其余按天分组、组内按时间新→旧
  List<Widget> _buildGroups(BuildContext context, List<dynamic> rawItems) {
    final items = rawItems.cast<ScheduleItem>();
    DateTime keyOf(ScheduleItem it) {
      final t = it.startTime ?? it.createdAt;
      return DateTime(t.year, t.month, t.day);
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));

    // ① 离今天最近的一条置顶（按日期差，未来优先于过去）
    ScheduleItem? nearest;
    int nearestScore = 1 << 30;
    for (final it in items) {
      final day = keyOf(it);
      final diff = day.difference(today).inDays;
      // 未来日期差值为正、优先；同距离时未来排前
      final score = diff.abs() * 2 + (diff < 0 ? 1 : 0);
      if (score < nearestScore) {
        nearestScore = score;
        nearest = it;
      }
    }

    final rest = items.where((e) => !identical(e, nearest)).toList();
    final groups = <DateTime, List<ScheduleItem>>{};
    for (final it in rest) {
      groups.putIfAbsent(keyOf(it), () => []).add(it);
    }
    final days = groups.keys.toList()
      ..sort((a, b) => b.compareTo(a)); // 新日期在上

    final children = <Widget>[];
    var index = 0;

    void addCard(ScheduleItem item) {
      children.add(FadeSlideIn(
        delay: Duration(milliseconds: 60 + (index * 45).clamp(0, 400)),
        child: ScheduleCard(
          key: ValueKey('card-${item.id}'),
          item: item,
          onTap: () => Navigator.of(context).push(
            GlassPageRoute(page: DetailPage(item: item)),
          ),
          onCopy: () => Clipboard.setData(ClipboardData(text: item.rawText)),
          onDelete: () {
            repository.remove(item.id);
          },
          onToggleDone: () {
            repository.setCompleted(item.id, !item.completed);
          },
        ),
      ));
      index++;
    }

    if (nearest != null) {
      children.add(Padding(
        padding: EdgeInsets.fromLTRB(6, 6, 6, 10),
        child: Row(
          children: [
            Icon(Icons.bolt_rounded, size: 15, color: Color(0xFF0A84FF)),
            SizedBox(width: 4),
            Text('最近',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0A84FF))),
          ],
        ),
      ));
      addCard(nearest);
    }

    for (final day in days) {
      final list = groups[day]!
        ..sort((a, b) {
          final ta = a.startTime ?? a.createdAt;
          final tb = b.startTime ?? b.createdAt;
          return tb.compareTo(ta); // 新→旧
        });
      final label = day == today
          ? '今天'
          : day == tomorrow
              ? '明天'
              : DateFormat('M月d日 EEEE').format(day);
      children.add(Padding(
        padding: EdgeInsets.fromLTRB(6, index == 0 ? 6 : 26, 6, 12),
        child: Row(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.fg(0.65))),
            SizedBox(width: 8),
            Text('${list.length} 项',
                style: TextStyle(
                    fontSize: 12, color: context.fg(0.45))),
          ],
        ),
      ));
      for (final item in list) {
        addCard(item);
      }
    }
    return children;
  }

  Widget _buildHeader(BuildContext context, int count) {
    final today = DateFormat('M月d日 EEEE').format(DateTime.now());
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('日程',
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: context.fg(1))),
                SizedBox(height: 4),
                Text(today,
                    style: TextStyle(
                        fontSize: 14, color: context.fg(0.65))),
              ],
            ),
          ),
          // 主界面右上角：保留液态玻璃（含按压挤压/回弹动效）
          GlassCard(
            radius: 20,
            blur: 16,
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.event_note_rounded,
                    size: 16, color: context.fg(1)),
                SizedBox(width: 6),
                Text('$count 项',
                    style: TextStyle(
                        fontSize: 13, color: context.fg(1), height: 1)),
              ],
            ),
          ),
          SizedBox(width: 10),
          // 主界面右上角：设置入口，保留液态玻璃动效
          GlassCard(
            radius: 20,
            blur: 16,
            padding: EdgeInsets.all(10),
            onTap: () => Navigator.of(context).push(GlassPageRoute(
              page: SettingsPage(
                  channelRepository: channelRepository,
                  repository: repository,
                  pipeline: pipeline,
                ),
            )),
            child: Icon(Icons.tune_rounded, size: 18, color: context.fg(1)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32),
        child: GlassCard(
          radius: 28,
          refract: true,
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded,
                  size: 40, color: context.fg(0.85)),
              SizedBox(height: 16),
              Text('还没有日程',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: context.fg(1))),
              SizedBox(height: 8),
              Text(
                '开启通知使用权后，来自微信、日历、邮件的日程通知会被自动识别并整理到这里。',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: context.fg(0.65)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showInputSheet(BuildContext context) {
    // 捕获新建按钮的全局矩形：面板从它「长出来」
    Rect origin = Rect.zero;
    final ro = _fabKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      origin = ro.localToGlobal(Offset.zero) & ro.size;
    }
    setState(() => _sheetOpen = true);
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭输入面板',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, __, ___) => _ManualInputSheet(pipeline: pipeline),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        // 弹簧手感：生长时轻微过冲（easeOutBack），收起时快速收回
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return AnimatedBuilder(
          animation: curved,
          builder: (context, _) {
            final spring = curved.value; // 0..~1.1（带回弹过冲）
            final t = spring.clamp(0.0, 1.0);
            final insets = MediaQuery.of(context).viewInsets.bottom;
            return Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, insets + 28),
                child: ClipPath(
                  key: _panelKey,
                  clipper: _GrowClipper(t: t, origin: origin),
                  child: Opacity(
                    opacity: Curves.easeIn.transform(t),
                    child: Transform.scale(
                      scale: 0.86 + 0.14 * spring,
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ).then((_) {
      if (mounted) setState(() => _sheetOpen = false);
    });
  }

  Widget _glassFab(BuildContext context) {
    // 主界面右下角：新建入口（卡片样式），AI 输入面板从它长出
    return GlassCard(
      key: _fabKey,
      radius: 22,
      blur: 18,
      tint: 0.22,
      padding: EdgeInsets.all(16),
      onTap: () => _showInputSheet(context),
      child: Icon(Icons.edit_note_rounded, color: context.fg(1), size: 24),
    );
  }
}

/// 手动输入消息 → 走同一条「关键词 → 本地模型 → AI 提取」管线
class _ManualInputSheet extends StatefulWidget {
  final NotificationPipeline? pipeline;
  _ManualInputSheet({this.pipeline});

  @override
  State<_ManualInputSheet> createState() => _ManualInputSheetState();
}

class _ManualInputSheetState extends State<_ManualInputSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final pipeline = widget.pipeline;
    final messenger = ScaffoldMessenger.of(context);
    if (pipeline == null) {
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text('分析管线尚未就绪，请稍后再试')),
      );
      return;
    }
    pipeline.handleManual(text);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(content: Text('已提交分析，判定与结果见 设置 → 日志')),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 不透明卡片样式
    return Container(
      padding: EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.isDark ? const Color(0xFF1C2440) : Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
            color: context.isDark
                ? Colors.white.withOpacity(0.12)
                : AppTheme.ink.withOpacity(0.10)),
        boxShadow: [
          BoxShadow(
            color: Colors.black
                .withOpacity(context.isDark ? 0.42 : 0.18),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded,
                  size: 20, color: Color(0xFF0A84FF)),
              SizedBox(width: 10),
              Expanded(
                child: Text('输入消息 · AI 添加日程',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: context.fg(1))),
              ),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Icon(Icons.close_rounded,
                    size: 20, color: context.fg(0.70)),
              ),
            ],
          ),
          SizedBox(height: 14),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 3,
            maxLines: 5,
            style: TextStyle(color: context.fg(1), fontSize: 15),
            cursorColor: Color(0xFF0A84FF),
            decoration: InputDecoration(
              hintText: '例如：明天下午 3 点在会议室评审，记得带电脑',
              hintStyle: TextStyle(color: context.fg(0.38), fontSize: 14),
              border: InputBorder.none,
              isDense: true,
            ),
          ),
          SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: _submit,
              child: Container(
                padding: EdgeInsets.symmetric(
                    horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: Color(0xFF0A84FF),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text('分析并添加',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 「生长」转场裁剪：裁剪区域从新建按钮的矩形（面板局部坐标）
/// 插值生长到整个面板，圆角随之放大——面板像从按钮里长出来一样。
class _GrowClipper extends CustomClipper<Path> {
  final double t; // 0..1 生长进度
  final Rect origin; // 新建按钮的全局矩形（零矩形时退化为面板中心小点）

  _GrowClipper({required this.t, required this.origin});

  @override
  Path getClip(Size size) {
    Rect start;
    final ro = _panelBox();
    if (origin != Rect.zero && ro != null) {
      final c = ro.globalToLocal(origin.center);
      start = Rect.fromCenter(
          center: c, width: origin.width, height: origin.height);
    } else {
      start = Rect.fromCenter(
          center: size.center(Offset.zero), width: 12, height: 12);
    }
    final end = Offset.zero & size;
    final rect = Rect.lerp(start, end, t)!;
    final radius = 22.0 + 6.0 * t;
    return Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  }

  RenderBox? _panelBox() {
    final ctx = _panelKey.currentContext;
    final ro = ctx?.findRenderObject();
    return ro is RenderBox && ro.hasSize ? ro : null;
  }

  @override
  bool shouldReclip(covariant _GrowClipper old) => old.t != t;
}

/// 全局面板 Key：供裁剪器把按钮全局坐标换算到面板局部坐标。
/// （同一时刻只有一个输入面板，安全复用）
final GlobalKey _panelKey = GlobalKey();
