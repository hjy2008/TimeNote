import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/theme/priority_style.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/data/repositories/channel_repository.dart';
import 'package:tasks_flutter/data/repositories/schedule_repository.dart';
import 'package:tasks_flutter/features/detail/detail_page.dart';
import 'package:tasks_flutter/features/home/home_page.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

/// 优先级功能 + 置顶联动：
/// - 识别出的日程默认「一般（蓝）」
/// - 左侧图标颜色 = 优先级（紧急红 / 中等黄 / 一般蓝）
/// - 过滤器新增优先级维度
/// - 置顶跳过已完成；完成 / 取消完成即时切换置顶
/// - 详情页与长按菜单都能改优先级

/// 假仓库：只维护内存列表，不碰 SQLite（widget 测试无需 path_provider）
class FakeScheduleRepository extends ScheduleRepository {
  FakeScheduleRepository(List<ScheduleItem> items) : _list = items;
  List<ScheduleItem> _list;

  @override
  List<ScheduleItem> get items => _list;

  @override
  Future<void> load() async {}

  @override
  Future<void> add(ScheduleItem item) async {
    _list = [..._list, item];
    notifyListeners();
  }

  @override
  Future<void> remove(String id) async {
    _list = _list.where((e) => e.id != id).toList();
    notifyListeners();
  }

  @override
  Future<void> setCompleted(String id, bool completed) async {
    _list = _list
        .map((e) => e.id == id ? e.copyWith(completed: completed) : e)
        .toList();
    notifyListeners();
  }

  @override
  Future<void> setPriority(String id, SchedulePriority priority) async {
    _list = _list
        .map((e) => e.id == id ? e.copyWith(priority: priority) : e)
        .toList();
    notifyListeners();
  }
}

ScheduleItem makeItem(
  String id, {
  DateTime? start,
  DateTime? created,
  bool completed = false,
  SchedulePriority priority = SchedulePriority.low,
}) {
  return ScheduleItem(
    id: id,
    title: id,
    startTime: start ?? DateTime.now(),
    sourceApp: '微信',
    rawText: id,
    confidence: 1,
    createdAt: created ?? DateTime.now(),
    completed: completed,
    priority: priority,
  );
}

List<String> cardIds(WidgetTester tester) => tester
    .widgetList<ScheduleCard>(find.byType(ScheduleCard))
    .map((c) => c.item.id)
    .toList();

Future<void> pumpHome(WidgetTester tester, ScheduleRepository repo) async {
  tester.view.physicalSize = const Size(440, 1700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: HomePage(repository: repo, channelRepository: ChannelRepository()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('默认优先级', () {
    test('模型默认「一般（蓝）」', () {
      final it = makeItem('x');
      expect(it.priority, SchedulePriority.low);
      expect(PriorityStyle.colorOf(it.priority), PriorityStyle.normal);
    });

    test('LLM 识别出的日程一律「一般（蓝）」，忽略模型给的 priority', () {
      final it = ScheduleItem.fromLlmJson(
        {'is_schedule': true, 'title': '项目评审', 'priority': 'high'},
        id: 'llm-1',
        sourceApp: '微信',
        rawText: '明天下午三点开项目评审会',
        confidence: 0.92,
      );
      expect(it.priority, SchedulePriority.low);
      expect(PriorityStyle.colorOf(it.priority), PriorityStyle.normal);
    });

    test('优先级 → 颜色映射：紧急红 / 中等黄 / 一般蓝', () {
      expect(PriorityStyle.colorOf(SchedulePriority.high), PriorityStyle.urgent);
      expect(
          PriorityStyle.colorOf(SchedulePriority.medium), PriorityStyle.medium);
      expect(PriorityStyle.colorOf(SchedulePriority.low), PriorityStyle.normal);
    });
  });

  testWidgets('左侧图标颜色 = 优先级（红 / 黄 / 蓝）', (tester) async {
    Future<Color?> iconColor(SchedulePriority p) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: ScheduleCard(item: makeItem('card', priority: p)),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final f = find.descendant(
        of: find.byType(ScheduleCard),
        matching: find.byIcon(Icons.event_available_rounded),
      );
      expect(f, findsOneWidget);
      return tester.widget<Icon>(f).color;
    }

    expect(await iconColor(SchedulePriority.high), PriorityStyle.urgent);
    expect(await iconColor(SchedulePriority.medium), PriorityStyle.medium);
    expect(await iconColor(SchedulePriority.low), PriorityStyle.normal);
  });

  testWidgets('置顶跳过已完成；取消完成后立刻回到置顶', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final tomorrow = today.add(const Duration(days: 1));
    final repo = FakeScheduleRepository([
      makeItem('today-done', start: today, completed: true),
      makeItem('tomorrow', start: tomorrow),
    ]);
    await pumpHome(tester, repo);

    expect(find.text('最近'), findsOneWidget);
    expect(cardIds(tester).first, 'tomorrow');

    // 完成的那条取消完成 → 置顶立即换回最近的一条
    await repo.setCompleted('today-done', false);
    await tester.pumpAndSettle();
    expect(cardIds(tester).first, 'today-done');

    // 再标记完成 → 顺延回明天那条
    await repo.setCompleted('today-done', true);
    await tester.pumpAndSettle();
    expect(cardIds(tester).first, 'tomorrow');
  });

  testWidgets('优先级过滤器：只显示该优先级，点第二次取消筛选', (tester) async {
    final now = DateTime.now();
    final base = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('urgent-one',
          start: base.add(const Duration(days: 1)),
          priority: SchedulePriority.high),
      makeItem('medium-one',
          start: base.add(const Duration(days: 2)),
          priority: SchedulePriority.medium),
      makeItem('normal-one',
          start: base.add(const Duration(days: 3)),
          priority: SchedulePriority.low),
    ]);
    await pumpHome(tester, repo);
    expect(cardIds(tester).length, 3);

    await tester.tap(find.text('紧急'));
    await tester.pumpAndSettle();
    expect(cardIds(tester), ['urgent-one']);

    // 再次点击选中的优先级 = 取消该筛选
    await tester.tap(find.text('紧急'));
    await tester.pumpAndSettle();
    expect(cardIds(tester).length, 3);

    // 中等优先级
    await tester.tap(find.text('中等'));
    await tester.pumpAndSettle();
    expect(cardIds(tester), ['medium-one']);
  });

  testWidgets('详情页可修改优先级并回调', (tester) async {
    tester.view.physicalSize = const Size(440, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SchedulePriority? changed;
    final it = makeItem('detail', start: DateTime.now());
    await tester.pumpWidget(MaterialApp(
      home: DetailPage(
        item: it,
        onPriorityChanged: (p) async => changed = p,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('优先级'), findsOneWidget);
    await tester.tap(find.text('紧急'));
    await tester.pumpAndSettle();
    expect(changed, SchedulePriority.high);
  });

  testWidgets('长按菜单可快速设置优先级', (tester) async {
    SchedulePriority? changed;
    final it = makeItem('menu', start: DateTime.now());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: ScheduleCard(
              item: it,
              onSetPriority: (p) => changed = p,
            ),
          ),
        ),
      ),
    ));
    await tester.longPress(find.byType(ScheduleCard));
    await tester.pumpAndSettle();
    expect(find.text('设为紧急'), findsOneWidget);

    await tester.tap(find.text('设为紧急'));
    await tester.pumpAndSettle();
    expect(changed, SchedulePriority.high);
  });
}
