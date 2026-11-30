import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/app_settings.dart';
import '../../core/theme/animations.dart';
import '../../core/theme/liquid_glass.dart';
import '../../core/theme/tag_icon.dart';
import '../../data/models/schedule_item.dart';
import '../../data/repositories/channel_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../services/background/message_guard.dart';
import '../../services/background/notification_pipeline.dart';
import '../detail/detail_page.dart';
import '../settings/settings_page.dart';
import '../trash/trash_page.dart';
import 'schedule_order.dart';
import 'widgets/llm_channel_status_chip.dart';
import 'widgets/notification_status_chip.dart';
import 'widgets/pinned_section.dart';
import 'widgets/schedule_card.dart';
import '../../core/theme/app_theme.dart';

/// 主页：时间线（置顶「最近」+ 其余严格按日程时间升序分组；错峰入场动画 + 平滑转场）
class HomePage extends StatefulWidget {
  final ScheduleRepository repository;
  final ChannelRepository channelRepository;
  final NotificationPipeline? pipeline;

  /// 手动输入的分析入口（默认为 pipeline.handleManual；测试可注入以便稳定
  /// 观察 加载 / 成功 / 失败 三种按钮状态）
  final Future<ScheduleItem?> Function(String text)? manualAnalyzer;

  /// 通知服务状态条的数据源（默认全局单例，测试可注入假控制器）
  final MessageGuardController? guardController;

  /// 通知服务自动重连后等待再刷新状态的时长（测试可设为 0）
  final Duration guardHealDelay;

  HomePage({
    super.key,
    required this.repository,
    required this.channelRepository,
    this.pipeline,
    this.manualAnalyzer,
    this.guardController,
    this.guardHealDelay = const Duration(milliseconds: 1200),
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final GlobalKey _fabKey = GlobalKey();
  bool _sheetOpen = false;

  /// 右下角按钮状态：空闲 / 分析中 / 成功 / 失败
  _ManualState _manualState = _ManualState.idle;
  int _manualRun = 0;

  /// 完成状态过滤：all / undone / done（初值 = 设置里的默认筛选）
  String _filter = 'all';

  /// 设置里「默认筛选」的上一份值：变了就同步切换当前筛选并置前
  late String _lastDefaultFilter = AppSettings.instance.defaultFilter;

  /// 正在退场的日程：id → 完成状态切换前后的两份快照。
  /// 「未完成」里标记完成、「已完成」里取消完成时，卡片都先留在原位播
  /// 「状态切换 → 向中心收缩 → 消失」，动画结束后才从列表移除
  /// （见 ScheduleCard.exitOnToggle）。
  final Map<String, _ExitingToggle> _exiting = {};

  /// 标签过滤：null = 全部，否则只看该标签
  String? _tagFilter;

  /// 当前有效的标签筛选（标签被删掉后自动视为「全部」）
  String? get _effectiveTagFilter =>
      AppSettings.instance.tagById(_tagFilter ?? '') != null ? _tagFilter : null;

  /// 过滤条件签名：变化时列表卡片会重新播「生长 + 淡入」入场动画
  String get _listSignature => '$_filter|${_effectiveTagFilter ?? 'all'}';

  @override
  void initState() {
    super.initState();
    // 默认筛选：进入日程页时按设置选中（设置页改过后立即同步）
    final def = AppSettings.sanitizeFilter(AppSettings.instance.defaultFilter);
    _filter = def;
    _lastDefaultFilter = def;
    AppSettings.instance.addListener(_onSettingsChanged);
    // 预读回收站数量：左下角按钮的角标要显示「回收站里有几条」
    repository.loadTrash();
  }

  @override
  void dispose() {
    AppSettings.instance.removeListener(_onSettingsChanged);
    super.dispose();
  }

  /// 设置页改了「默认筛选」→ 当前筛选跟着切过去
  void _onSettingsChanged() {
    final def = AppSettings.sanitizeFilter(AppSettings.instance.defaultFilter);
    if (def == _lastDefaultFilter) return;
    _lastDefaultFilter = def;
    if (!mounted) return;
    setState(() {
      _filter = def;
      _exiting.clear();
    });
  }

  ScheduleRepository get repository => widget.repository;
  ChannelRepository get channelRepository => widget.channelRepository;
  NotificationPipeline? get pipeline => widget.pipeline;

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            SafeArea(
          bottom: false,
          child: ListenableBuilder(
            // 同时监听设置：滑动方向对调后立刻作用到已挂载的列表卡片
            listenable: Listenable.merge([repository, AppSettings.instance]),
            builder: (context, _) {
              final all = repository.items;
              final items = _visibleItems(all);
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
                                  _emptyLabel(),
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
            // 左下角：回收站入口（与右下角 AI 按钮同款；角标显示回收站条数）
            if (!_sheetOpen)
              Positioned(
                left: 16,
                bottom: 16 + MediaQuery.of(context).padding.bottom,
                child: _glassTrashFab(context),
              ),
          ],
        ),
        // 输入面板展开期间隐藏新建按钮（面板就是从它长出来的）
        floatingActionButton:
            _sheetOpen ? null : _glassFab(context),
      ),
    );
  }

  /// 过滤条：第一行按完成状态，第二行按标签
  Widget _buildFilterBar(BuildContext context, List<ScheduleItem> all) {
    final done = all.where((e) => e.completed).length;
    final undone = all.length - done;

    Widget pill({
      required String label,
      required bool selected,
      required VoidCallback onTap,
      Color? anchor,
      Widget? leading,
    }) {
      final accent = anchor ?? const Color(0xFF0A84FF);
      return GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? accent.withOpacity(0.16) : context.fg(0.06),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? accent : context.fg(0.12)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[
                leading,
                SizedBox(width: 5),
              ],
              Text(label,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? accent : context.fg(0.65))),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 默认筛选排在最前面（设置 → 默认筛选）；其余保持 全部 / 未完成 / 已完成
        Row(
          children: [
            for (final (i, f) in _orderedFilters().indexed) ...[
              if (i > 0) SizedBox(width: 8),
              pill(
                label: switch (f) {
                  'undone' => '未完成 $undone',
                  'done' => '已完成 $done',
                  _ => '全部 ${all.length}',
                },
                selected: _filter == f,
                onTap: () => setState(() {
                  _filter = f;
                  _exiting.clear(); // 切筛选时取消进行中的退场动画
                }),
              ),
            ],
          ],
        ),
        SizedBox(height: 8),
        // 标签过滤：点已选中的再次点击 = 取消筛选
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Text('标签',
                  style: TextStyle(fontSize: 12, color: context.fg(0.45))),
              SizedBox(width: 8),
              pill(
                label: '全部',
                selected: _effectiveTagFilter == null,
                onTap: () => setState(() {
                  _tagFilter = null;
                  _exiting.clear(); // 切标签过滤时取消进行中的退场动画
                }),
              ),
              for (final tag in AppSettings.instance.tags) ...[
                SizedBox(width: 8),
                pill(
                  label: tag.name,
                  leading: TagIcon(tag: tag, size: 12),
                  anchor: Color(tag.color),
                  selected: _effectiveTagFilter == tag.id,
                  onTap: () => setState(() {
                    _tagFilter =
                        _effectiveTagFilter == tag.id ? null : tag.id;
                    _exiting.clear(); // 切标签过滤时取消进行中的退场动画
                  }),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 过滤结果为空时的提示文案
  String _emptyLabel() {
    final tagId = _effectiveTagFilter;
    if (tagId != null) {
      return '没有「${AppSettings.instance.tagFor(tagId).name}」标签的日程';
    }
    return _filter == 'done' ? '还没有已完成的日程' : '没有未完成的日程';
  }

  /// 「最近」置顶之后，其余**严格按日程里提取出的开始时间**升序分组：
  /// 今天 → 明天 → 以后 → 过去的日期（最近的过去优先）→ 时间待定。
  List<Widget> _buildGroups(BuildContext context, List<ScheduleItem> items) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final yesterday = today.subtract(const Duration(days: 1));

    // ① 置顶：未完成中距今天最近的一条；距离相同时先收到的优先。
    //    完成一条后下一次 build 会自动顺延给下一条最近的。
    //    正在退场的卡片按「切换前」的状态参与选择：先播完动画，置顶再换人。
    final pinCandidates = [
      for (final e in items) _exiting[e.id]?.before ?? e,
    ];
    final nearestId = pickPinned(pinCandidates, now: now)?.id;
    final nearest = nearestId == null
        ? null
        : items.firstWhere((e) => e.id == nearestId);
    final rest = items.where((e) => e.id != nearestId).toList();
    final groups = <DateTime, List<ScheduleItem>>{};
    final undated = <ScheduleItem>[];
    for (final it in rest) {
      final day = scheduledDayOf(it);
      if (day == null) {
        undated.add(it); // 时间待定：没有可排序的时间，放在最后
      } else {
        groups.putIfAbsent(day, () => []).add(it);
      }
    }
    // 日期顺序：今天 / 未来按日期升序在前，过去按日期倒序在后（最近的过去优先）
    final days = groups.keys.toList()
      ..sort((a, b) {
        final aFuture = !a.isBefore(today);
        final bFuture = !b.isBefore(today);
        if (aFuture != bFuture) return aFuture ? -1 : 1;
        return aFuture ? a.compareTo(b) : b.compareTo(a);
      });
    undated.sort(compareByScheduleTime);

    final children = <Widget>[];
    var index = 0;

    Widget buildCard(ScheduleItem item) {
      final exiting = _exiting.containsKey(item.id);
      return ScheduleCard(
        key: ValueKey('card-${item.id}'),
        item: item,
        exitOnToggle: exiting,
        onExitFinished: exiting ? () => _onExitFinished(item.id) : null,
        onTap: () => Navigator.of(context).push(
          GlassPageRoute(
            page: DetailPage(
              item: item,
              onTagChanged: (tagId) => repository.setTag(item.id, tagId),
              onSave: (updated) => repository.updateDetail(
                updated.id,
                title: updated.title,
                startTime: updated.startTime,
                endTime: updated.endTime,
                location: updated.location,
              ),
            ),
          ),
        ),
        onSetTag: (tagId) => repository.setTag(item.id, tagId),
        onCopy: () => Clipboard.setData(ClipboardData(text: item.rawText)),
        onDelete: () {
          repository.remove(item.id);
        },
        onToggleDone: () => _toggleDone(item),
      );
    }

    void addCard(ScheduleItem item) {
      // key 里带过滤条件：切换 全部 / 未完成 / 已完成（或标签）时卡片重新挂载，
      // 从而重播「从缩小生长到原大小 + 淡入上滑」的入场动画。
      children.add(FadeSlideIn(
        key: ValueKey('enter-$_listSignature-${item.id}'),
        delay: Duration(milliseconds: 40 + (index * 40).clamp(0, 360)),
        duration: const Duration(milliseconds: 520),
        offsetY: 12,
        fromScale: 0.86,
        child: buildCard(item),
      ));
      index++;
    }

    if (nearest != null) {
      // 置顶卡片带切换动画：换人时旧卡淡出收缩、新卡从上方轻落
      // 外层同样包一层生长入场：切换 全部 / 未完成 / 已完成 或标签过滤时，
      // 置顶卡也一起「长出来」。key 只带过滤签名（不带 id）——
      // 置顶换人时 key 不变，PinnedSection 内部的切换动画照常工作。
      children.add(FadeSlideIn(
        key: ValueKey('enter-$_listSignature-pinned'),
        duration: const Duration(milliseconds: 520),
        offsetY: 12,
        fromScale: 0.86,
        child: PinnedSection(
          key: const ValueKey('pinned-section'),
          item: nearest,
          card: buildCard(nearest),
        ),
      ));
    }

    // 分组标题：日期名 + 当天项数
    void addHeader(String label, int count) {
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
            Text('$count 项',
                style: TextStyle(
                    fontSize: 12, color: context.fg(0.45))),
          ],
        ),
      ));
    }

    String dayLabel(DateTime day) {
      if (day == today) return '今天';
      if (day == tomorrow) return '明天';
      if (day == yesterday) return '昨天';
      return DateFormat('M月d日 EEEE').format(day);
    }

    for (final day in days) {
      // 组内按开始时间从早到晚（同一时刻按接收时间早→晚）
      final list = groups[day]!..sort(compareByScheduleTime);
      addHeader(dayLabel(day), list.length);
      for (final item in list) {
        addCard(item);
      }
    }

    // 「时间待定」统一放最后：没有可排序的时间，不跟具体日期混排
    if (undated.isNotEmpty) {
      addHeader('时间待定', undated.length);
      for (final item in undated) {
        addCard(item);
      }
    }
    return children;
  }

  /// 筛选条顺序：默认筛选在前，其余按 全部 / 未完成 / 已完成
  List<String> _orderedFilters() {
    final def = AppSettings.sanitizeFilter(AppSettings.instance.defaultFilter);
    return [def, ...AppSettings.filterOptions.where((f) => f != def)];
  }

  /// 当前筛选下要渲染的列表；正在退场的卡片（切换后的状态）按原顺序插回原位
  List<ScheduleItem> _visibleItems(List<ScheduleItem> all) {
    final completedFilter = switch (_filter) {
      'done' => true,
      'undone' => false,
      _ => null,
    };
    final visible = filterSchedules(
      all,
      completed: completedFilter,
      tagId: _effectiveTagFilter,
    );
    if (_exiting.isEmpty) return visible;
    final visibleIds = visible.map((e) => e.id).toSet();
    final merged = <ScheduleItem>[];
    for (final item in all) {
      if (visibleIds.contains(item.id)) {
        merged.add(_exiting[item.id]?.after ?? item);
      } else if (_exiting.containsKey(item.id)) {
        merged.add(_exiting[item.id]!.after);
      }
    }
    return merged;
  }

  /// 完成 / 取消完成。
  ///
  /// 当前筛选下这条要消失时（未完成里标记完成 / 已完成里取消完成），
  /// 先留在列表里显示切换后的状态并播退场动画，动画结束
  /// （ScheduleCard.onExitFinished）后才真正移除；「全部」里则保留卡片。
  void _toggleDone(ScheduleItem item) {
    final next = item.copyWith(completed: !item.completed);
    final willVanish = (_filter == 'undone' && !item.completed) ||
        (_filter == 'done' && item.completed);
    if (!willVanish) {
      repository.setCompleted(item.id, next.completed);
      return;
    }
    setState(() => _exiting[item.id] = _ExitingToggle(item, next));
    repository.setCompleted(item.id, next.completed);
  }

  void _onExitFinished(String id) {
    if (!mounted) return;
    setState(() => _exiting.remove(id));
  }

  Widget _buildHeader(BuildContext context, int count) {
    final today = DateFormat('M月d日 EEEE').format(DateTime.now());
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('时笺',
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
          SizedBox(height: 12),
          // 通知服务状态：未授权 / 未连接 / 已连接；点按重新查询并自动重连
          NotificationStatusChip(
            controller: widget.guardController,
            healDelay: widget.guardHealDelay,
          ),
          // 大模型状态：没有可用渠道时才出现，点按直达「添加渠道」
          LlmChannelStatusChip(repository: channelRepository),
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
    showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭输入面板',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 420),
      // 自定义浮层没有 Scaffold/Material 祖先：MaterialApp 会给无 Material 的
      // 文本套上「黄色双下划线」的 fallback 样式（_errorTextStyle），
      // 这里补一个透明 Material 提供正常的 DefaultTextStyle。
      pageBuilder: (_, __, ___) => const Material(
        type: MaterialType.transparency,
        child: _ManualInputSheet(),
      ),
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
    ).then((result) {
      if (!mounted) return;
      setState(() => _sheetOpen = false);
      if (result is String && result.isNotEmpty) _analyzeManual(result);
    });
  }

  /// 手动分析：驱动右下角按钮「转圈 → 绿勾 / 红叹号 → 恢复」
  Future<void> _analyzeManual(String text) async {
    final run = ++_manualRun;
    setState(() => _manualState = _ManualState.loading);

    ScheduleItem? item;
    try {
      final analyzer = widget.manualAnalyzer;
      item = analyzer != null
          ? await analyzer(text)
          : await pipeline?.handleManual(text);
    } catch (_) {
      item = null;
    }
    if (!mounted || run != _manualRun) return;

    final ok = item != null;
    setState(() =>
        _manualState = ok ? _ManualState.success : _ManualState.failed);
    // 结果反馈只在按钮上表达（绿勾 / 红叹号 + 震动），不再弹底部提示条。
    if (ok) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.heavyImpact();
    }

    // 结果图标停留一会儿，再恢复成新建图标
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (!mounted || run != _manualRun) return;
    setState(() => _manualState = _ManualState.idle);
  }

  /// 左下角回收站按钮：与右下角新建按钮同款玻璃卡，右上角带条数角标
  Widget _glassTrashFab(BuildContext context) {
    final count = repository.trashed.length;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GlassCard(
          key: const ValueKey('trash-fab'),
          radius: 22,
          blur: 18,
          tint: 0.22,
          padding: EdgeInsets.all(16),
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).push(GlassPageRoute(
              page: TrashPage(repository: repository),
            ));
          },
          child: Icon(Icons.delete_outline_rounded,
              color: context.fg(1), size: 24),
        ),
        if (count > 0)
          Positioned(
            right: -5,
            top: -5,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              constraints: const BoxConstraints(minWidth: 18),
              decoration: BoxDecoration(
                color: const Color(0xFFFF3B30),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: Colors.white.withOpacity(0.85)),
              ),
              child: Text(
                count > 99 ? '99+' : '$count',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 10.5,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: Colors.white),
              ),
            ),
          ),
      ],
    );
  }

  Widget _glassFab(BuildContext context) {
    // 主界面右下角：新建入口（卡片样式），AI 输入面板从它长出；
    // 手动分析期间原地变成加载圈，结束后短暂显示 成功绿勾 / 失败红叹号。
    final state = _manualState;
    return GlassCard(
      key: _fabKey,
      radius: 22,
      blur: 18,
      tint: 0.22,
      padding: EdgeInsets.all(16),
      onTap: state == _ManualState.loading
          ? null
          : () => _showInputSheet(context),
      child: SizedBox(
        width: 24,
        height: 24,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.7, end: 1).animate(animation),
              child: child,
            ),
          ),
          child: switch (state) {
            _ManualState.loading =>
              const _FabSpinner(key: ValueKey('fab-loading')),
            _ManualState.success => const _PopIcon(
                key: ValueKey('fab-success'),
                icon: Icons.check_rounded,
                color: Color(0xFF34C759),
              ),
            _ManualState.failed => const _ShakeIcon(
                key: ValueKey('fab-failed'),
                icon: Icons.priority_high_rounded,
                color: Color(0xFFFF3B30),
              ),
            _ManualState.idle => Icon(Icons.edit_note_rounded,
                key: ValueKey('fab-idle'),
                color: context.fg(1),
                size: 24),
          },
        ),
      ),
    );
  }
}

/// 手动输入消息：只负责收集文本，分析由主页执行并驱动右下角按钮状态
class _ManualInputSheet extends StatefulWidget {
  const _ManualInputSheet({super.key});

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
    // 只收集文本；主页拿到后执行分析，并驱动右下角按钮的加载/结果动画
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    // 不透明卡片样式（颜色走调色板，深浅色切换时一起渐变）
    final palette = context.palette;
    return Container(
      padding: EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.panelFill,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
            color: palette.mix(AppTheme.ink.withOpacity(0.10),
                Colors.white.withOpacity(0.12))),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(palette.mixD(0.18, 0.42)),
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

/// 完成状态切换后正在退场的卡片：切换前 / 后的两份快照。
/// 渲染用 after（卡片先显示切换后的样子），置顶选择用 before（避免动画中途换人）。
class _ExitingToggle {
  final ScheduleItem before;
  final ScheduleItem after;
  const _ExitingToggle(this.before, this.after);
}

/// 右下角按钮状态：空闲 / 分析中 / 成功 / 失败
enum _ManualState { idle, loading, success, failed }

/// 分析中：转圈加载
class _FabSpinner extends StatelessWidget {
  const _FabSpinner({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2.4,
          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF0A84FF)),
        ),
      ),
    );
  }
}

/// 成功：弹性放大落定的图标（打勾）
class _PopIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _PopIcon({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.35, end: 1),
      duration: const Duration(milliseconds: 560),
      curve: Curves.elasticOut,
      builder: (context, v, child) => Transform.scale(scale: v, child: child),
      child: Icon(icon, color: color, size: 24),
    );
  }
}

/// 失败：放大同时左右轻抖的图标（叹号）
class _ShakeIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _ShakeIcon({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) {
        final scale = 0.45 + 0.55 * Curves.easeOutBack.transform(v);
        final dx = math.sin(v * math.pi * 4) * 3.2 * (1 - v);
        return Transform.translate(
          offset: Offset(dx, 0),
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: Icon(icon, color: color, size: 24),
    );
  }
}
