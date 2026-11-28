import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

import 'support/test_fakes.dart';

/// 完成退场动画：当前筛选下这条要离开列表时（未完成里标记完成 /
/// 已完成里取消完成），卡片先显示切换后的状态，再向中间收缩淡出、
/// 高度收起，最后才消失（而不是立刻消失）。
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  testWidgets('未完成里标记完成：先保留完成态，再收缩消失', (tester) async {
    await AppSettings.instance.setDefaultFilter('undone');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('a', start: today),
    ]);
    await pumpHome(tester, repo);
    expect(cardIds(tester), ['a']);

    // 右滑标记完成
    await tester.drag(find.byType(ScheduleCard), const Offset(90, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 先留在列表里并显示完成态（灰勾 + 划线）
    expect(cardIds(tester), ['a']);
    final title = tester.widget<Text>(find.text('a').first);
    expect(title.style?.decoration, TextDecoration.lineThrough);

    // 播完退场动画后才消失
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleCard), findsNothing);
    expect(repo.items.single.completed, isTrue);

    // 空状态卡片入场动画的延时 Timer：推一下假时钟，避免 teardown 报 Pending timers
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  });

  testWidgets('已完成里取消完成：同样先显示未完成态，再收缩消失', (tester) async {
    await AppSettings.instance.setDefaultFilter('done');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('a', start: today, completed: true),
    ]);
    await pumpHome(tester, repo);
    expect(cardIds(tester), ['a']);

    // 右滑取消完成
    await tester.drag(find.byType(ScheduleCard), const Offset(90, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 先留在列表里并显示「未完成」的样子（没有划线）
    expect(cardIds(tester), ['a']);
    final title = tester.widget<Text>(find.text('a').first);
    expect(title.style?.decoration, TextDecoration.none);

    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleCard), findsNothing);
    expect(repo.items.single.completed, isFalse);

    // 空状态卡片入场动画的延时 Timer：推一下假时钟
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  });

  testWidgets('全部筛选里标记完成：卡片保留，不播退场', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('a', start: today),
    ]);
    await pumpHome(tester, repo);
    expect(cardIds(tester), ['a']);

    await tester.drag(find.byType(ScheduleCard), const Offset(90, 0));
    await tester.pumpAndSettle();

    expect(cardIds(tester), ['a']); // 仍在列表里
    expect(repo.items.single.completed, isTrue);
    final title = tester.widget<Text>(find.text('a').first);
    expect(title.style?.decoration, TextDecoration.lineThrough);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  });
}
