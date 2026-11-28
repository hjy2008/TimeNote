import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/core/tags/app_tag.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/features/detail/detail_page.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

import 'support/test_fakes.dart';

/// 标签功能（2.15.0 取代「优先级」三档）：
/// - 默认标签：紧急（红）/ 中等（黄）/ 一般（蓝），新日程用「默认标签」
/// - 卡片左侧图标 = 标签自带图标 + 标签颜色
/// - 标签过滤器（可叠加完成状态，再点取消）
/// - 详情页 / 长按菜单都能改标签
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  group('默认标签', () {
    test('默认三档与默认标签', () {
      final s = AppSettings.instance;
      expect(s.tags.map((e) => e.name), ['紧急', '中等', '一般']);
      expect(s.defaultTagId, TagCatalog.normalId);
      expect(s.tagFor(TagCatalog.urgentId).color, 0xFFFF3B30);
      expect(s.tagFor(TagCatalog.mediumId).color, 0xFFFFB300);
      expect(s.tagFor(TagCatalog.normalId).color, 0xFF0A84FF);
    });

    test('新日程默认带「一般」标签', () {
      expect(makeItem('x').tagId, TagCatalog.normalId);
    });

    test('识别日程时忽略模型给的 priority，使用传入的默认标签', () {
      final it = ScheduleItem.fromLlmJson(
        {'is_schedule': true, 'title': '项目评审', 'priority': 'high'},
        id: 'llm-1',
        sourceApp: '微信',
        rawText: '明天下午三点开项目评审会',
        confidence: 0.92,
        tagId: TagCatalog.urgentId,
      );
      expect(it.tagId, TagCatalog.urgentId);
    });

    test('未知 / 已删除标签渲染时兜底到默认标签', () {
      final s = AppSettings.instance;
      expect(s.tagFor('deleted-tag').id, TagCatalog.normalId);
      // 连标签列表都为空（数据损坏）时兜底最后一个默认标签
      s.tags = const [];
      s.defaultTagId = 'ghost';
      expect(s.tagFor('ghost').name, '一般');
      s.tags = TagCatalog.defaults;
      s.defaultTagId = TagCatalog.normalId;
    });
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

  testWidgets('卡片左侧显示标签图标和标签颜色', (tester) async {
    Future<Color?> leftIconColor(String tagId) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: ScheduleCard(item: makeItem('card', tagId: tagId)),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final icons = tester
          .widgetList<Icon>(find.descendant(
            of: find.byType(ScheduleCard),
            matching: find.byType(Icon),
          ))
          .toList();
      // 第一个 Icon 是左侧标签图标
      return icons.first.color;
    }

    expect(await leftIconColor(TagCatalog.urgentId),
        const Color(0xFFFF3B30));
    expect(await leftIconColor(TagCatalog.mediumId),
        const Color(0xFFFFB300));
    expect(await leftIconColor(TagCatalog.normalId),
        const Color(0xFF0A84FF));
  });

  testWidgets('标签过滤器：只显示该标签，点第二次取消筛选', (tester) async {
    final now = DateTime.now();
    final base = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('urgent-one',
          start: base.add(const Duration(days: 1)),
          tagId: TagCatalog.urgentId),
      makeItem('medium-one',
          start: base.add(const Duration(days: 2)),
          tagId: TagCatalog.mediumId),
      makeItem('normal-one',
          start: base.add(const Duration(days: 3)),
          tagId: TagCatalog.normalId),
    ]);
    await pumpHome(tester, repo);
    expect(cardIds(tester).length, 3);

    await tester.tap(find.text('紧急'));
    await tester.pumpAndSettle();
    expect(cardIds(tester), ['urgent-one']);

    // 再次点击选中的标签 = 取消该筛选
    await tester.tap(find.text('紧急'));
    await tester.pumpAndSettle();
    expect(cardIds(tester).length, 3);

    await tester.tap(find.text('中等'));
    await tester.pumpAndSettle();
    expect(cardIds(tester), ['medium-one']);
  });

  testWidgets('详情页可修改标签并回调', (tester) async {
    tester.view.physicalSize = const Size(440, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    String? changed;
    final it = makeItem('detail', start: DateTime.now());
    await tester.pumpWidget(MaterialApp(
      home: DetailPage(
        item: it,
        onTagChanged: (tagId) async => changed = tagId,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('标签'), findsOneWidget);
    await tester.tap(find.text('中等'));
    await tester.pumpAndSettle();
    expect(changed, TagCatalog.mediumId);
  });

  testWidgets('长按菜单可快速设置标签', (tester) async {
    String? changed;
    final it = makeItem('menu', start: DateTime.now());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: ScheduleCard(
              item: it,
              onSetTag: (tagId) => changed = tagId,
            ),
          ),
        ),
      ),
    ));
    await tester.longPress(find.byType(ScheduleCard));
    await tester.pumpAndSettle();
    expect(find.text('设为「紧急」'), findsOneWidget);

    await tester.tap(find.text('设为「紧急」'));
    await tester.pumpAndSettle();
    expect(changed, TagCatalog.urgentId);
  });

  testWidgets('自定义标签名会出现在长按菜单里', (tester) async {
    final settings = AppSettings.instance;
    await settings.addTag(const AppTag(
      id: 'tag-work',
      name: '工作',
      color: 0xFF34C759,
      icon: 'work',
    ));
    String? changed;
    final it = makeItem('menu2', start: DateTime.now());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: ScheduleCard(
              item: it,
              onSetTag: (tagId) => changed = tagId,
            ),
          ),
        ),
      ),
    ));
    await tester.longPress(find.byType(ScheduleCard));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设为「工作」'));
    await tester.pumpAndSettle();
    expect(changed, 'tag-work');
  });
}
