import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';

import 'support/test_fakes.dart';

/// 默认筛选（设置 → 默认筛选）：全部 / 未完成 / 已完成。
/// 日程页进入时选中它，并把这一项排在最前面。
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  test('默认是「全部」；非法值回落全部', () {
    expect(AppSettings.instance.defaultFilter, 'all');
    expect(AppSettings.sanitizeFilter('undone'), 'undone');
    expect(AppSettings.sanitizeFilter('done'), 'done');
    expect(AppSettings.sanitizeFilter('bogus'), 'all');
    expect(AppSettings.sanitizeFilter(null), 'all');
  });

  test('设置默认筛选后立即生效（内存状态）', () async {
    await AppSettings.instance.setDefaultFilter('undone');
    expect(AppSettings.instance.defaultFilter, 'undone');
    await AppSettings.instance.setDefaultFilter('done');
    expect(AppSettings.instance.defaultFilter, 'done');
  });

  testWidgets('日程页默认选中设置里的筛选，且该项排在最前面', (tester) async {
    await AppSettings.instance.setDefaultFilter('undone');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('undone-1', start: today),
      makeItem('done-1',
          start: today.add(const Duration(days: 1)), completed: true),
    ]);

    await pumpHome(tester, repo);

    // 默认「未完成」：已完成那条不显示
    expect(cardIds(tester), ['undone-1']);
    // 默认项排在最前（第一个筛选胶囊）
    final undoneX = tester.getTopLeft(find.text('未完成 1')).dx;
    final allX = tester.getTopLeft(find.text('全部 2')).dx;
    final doneX = tester.getTopLeft(find.text('已完成 1')).dx;
    expect(undoneX, lessThan(allX));
    expect(undoneX, lessThan(doneX));
  });

  testWidgets('在设置里改默认筛选后，日程页立即切换', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('undone-1', start: today),
      makeItem('done-1',
          start: today.add(const Duration(days: 1)), completed: true),
    ]);
    await pumpHome(tester, repo);
    // 默认「全部」：两条都在
    expect(cardIds(tester).length, 2);

    await AppSettings.instance.setDefaultFilter('done');
    await tester.pumpAndSettle();
    expect(cardIds(tester), ['done-1']);

    await AppSettings.instance.setDefaultFilter('undone');
    await tester.pumpAndSettle();
    expect(cardIds(tester), ['undone-1']);

    await AppSettings.instance.setDefaultFilter('all');
    await tester.pumpAndSettle();
    expect(cardIds(tester).length, 2);

    // 卡片入场动画的延时 Timer 还在队列里：多推一会儿，避免 test 结束时
    // 报 "Pending timers"（pumpAndSettle 在无帧调度时不会主动推进假时钟）
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  });
}
