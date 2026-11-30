import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/features/settings/tag_settings_page.dart';

import 'support/test_fakes.dart';

/// 标签顺序：设置页长按拖拽调整 → 日程页标签过滤 / 长按菜单 / 详情页
/// 都按同一顺序展示。
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  group('AppSettings.reorderTags', () {
    test('往后拖：紧急移到末尾', () async {
      await AppSettings.instance.reorderTags(0, 3);
      expect(AppSettings.instance.tags.map((e) => e.name).toList(),
          ['中等', '一般', '紧急']);
    });

    test('往前拖：一般移到最前', () async {
      await AppSettings.instance.reorderTags(2, 0);
      expect(AppSettings.instance.tags.map((e) => e.name).toList(),
          ['一般', '紧急', '中等']);
    });

    test('原地 / 越界都不改变顺序', () async {
      final before = AppSettings.instance.tags;
      await AppSettings.instance.reorderTags(1, 1);
      await AppSettings.instance.reorderTags(0, 0);
      await AppSettings.instance.reorderTags(99, 0);
      await AppSettings.instance.reorderTags(0, -3);
      expect(AppSettings.instance.tags, same(before));
      expect(AppSettings.instance.tags.map((e) => e.name).toList(),
          ['紧急', '中等', '一般']);
    });
  });

  Future<void> pumpTagPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(440, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: TagSettingsPage(repository: FakeScheduleRepository(const [])),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('设置页拖拽回调改顺序后，标签列表立即重排', (tester) async {
    await pumpTagPage(tester);
    expect(find.byType(ReorderableListView), findsOneWidget);

    // 模拟长按拖动后 ReorderableListView 的回调：把第一项（紧急）拖到最后
    final list =
        tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorder!(0, 3);
    await tester.pumpAndSettle();

    expect(AppSettings.instance.tags.map((e) => e.name).toList(),
        ['中等', '一般', '紧急']);
    // 页面上的行顺序也跟着变
    expect(tester.getTopLeft(find.text('紧急')).dy,
        greaterThan(tester.getTopLeft(find.text('中等')).dy));
    expect(tester.getTopLeft(find.text('紧急')).dy,
        greaterThan(tester.getTopLeft(find.text('一般')).dy));
  });

  testWidgets('日程页的标签过滤顺序跟随设置顺序', (tester) async {
    // 设置里把「紧急」拖到最后 → 过滤条变成 中等 / 一般 / 紧急
    await AppSettings.instance.reorderTags(0, 3);
    final repo = FakeScheduleRepository([makeItem('sched-1')]);
    await pumpHome(tester, repo);

    final xMedium = tester.getTopLeft(find.text('中等')).dx;
    final xNormal = tester.getTopLeft(find.text('一般')).dx;
    final xUrgent = tester.getTopLeft(find.text('紧急')).dx;
    expect(xMedium, lessThan(xNormal));
    expect(xNormal, lessThan(xUrgent));
  });
}
