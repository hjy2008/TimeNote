import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/core/theme/animations.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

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

  testWidgets('切换过滤器时，新出现的卡片播「生长 + 淡入」动画', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('undone-1', start: today, created: DateTime(2026, 1, 1)),
      makeItem('done-1',
          start: today.add(const Duration(days: 1)),
          completed: true,
          created: DateTime(2026, 1, 2)),
    ]);
    await pumpHome(tester, repo);
    expect(cardIds(tester).length, 2);

    // 切到「已完成」：新出现的卡片从缩小 + 半透明状态开始生长
    await tester.tap(find.text('已完成 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(cardIds(tester), ['done-1']);
    final entry = find
        .ancestor(
            of: find.byType(ScheduleCard),
            matching: find.byType(FadeSlideIn))
        .first;
    final faded = tester
        .widgetList<Opacity>(
            find.descendant(of: entry, matching: find.byType(Opacity)))
        .first;
    expect(faded.opacity, lessThan(1.0));
    final transforms = tester
        .widgetList<Transform>(
            find.descendant(of: entry, matching: find.byType(Transform)))
        .toList();
    // [0] 上滑平移；[1] 生长缩放（< 1 说明还在「长」）。
    // 注意 Matrix4 的 z 轴固定为 1，getMaxScaleOnAxis 会恒为 1，这里取 x 轴缩放。
    expect(transforms.length, greaterThanOrEqualTo(2));
    expect(transforms[1].transform.storage[0], lessThan(1.0));

    await tester.pumpAndSettle();
    // 动画结束后恢复原大小、完全不透明
    final settled = tester
        .widgetList<Opacity>(
            find.descendant(of: entry, matching: find.byType(Opacity)))
        .first;
    expect(settled.opacity, 1.0);

    // 切回「全部」：两张都重新生长出现
    await tester.tap(find.text('全部 2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(cardIds(tester).length, 2);
    await tester.pumpAndSettle();
  });
}
