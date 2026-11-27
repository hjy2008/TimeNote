import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

import 'support/test_fakes.dart';

/// 置顶（最近）切换动画：
/// - 切换过程中新旧两张置顶卡片同时存在（AnimatedSwitcher 交叉过渡）
/// - 动画结束后只剩新的置顶卡片
/// - 「最近」图标在切换时做一次脉冲
void main() {
  Finder switcher() => find.byKey(const ValueKey('pinned-switcher'));

  List<ScheduleCard> pinnedCards(WidgetTester tester) => tester
      .widgetList<ScheduleCard>(
          find.descendant(of: switcher(), matching: find.byType(ScheduleCard)))
      .toList();

  double boltScale(WidgetTester tester) {
    final f = find
        .ancestor(
          of: find.byIcon(Icons.bolt_rounded),
          matching: find.byType(Transform),
        )
        .first;
    return tester.widget<Transform>(f).transform.getMaxScaleOnAxis();
  }

  testWidgets('置顶切换有交叉过渡动画，「最近」图标脉冲', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final tomorrow = today.add(const Duration(days: 1));
    final repo = FakeScheduleRepository([
      makeItem('today', start: today),
      makeItem('tomorrow', start: tomorrow),
    ]);
    await pumpHome(tester, repo);

    expect(switcher(), findsOneWidget);
    expect(pinnedCards(tester).length, 1);
    expect(pinnedCards(tester).first.item.id, 'today');

    // 把置顶那条标记完成 → 新置顶入场、旧置顶退场（过渡期间两张卡共存）
    await repo.setCompleted('today', true);
    await tester.pump(); // 应用新状态，动画开始
    await tester.pump(const Duration(milliseconds: 120));
    expect(pinnedCards(tester).length, 2, reason: '切换过程中应同时存在新旧置顶卡片');
    expect(boltScale(tester), greaterThan(1.02), reason: '「最近」图标应在切换时脉冲');

    await tester.pumpAndSettle();
    expect(pinnedCards(tester).length, 1);
    expect(pinnedCards(tester).first.item.id, 'tomorrow');
    expect(boltScale(tester), closeTo(1.0, 0.01), reason: '脉冲结束后图标恢复原大小');
  });

  testWidgets('取消完成后置顶切回，同样有过渡动画', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final tomorrow = today.add(const Duration(days: 1));
    final repo = FakeScheduleRepository([
      makeItem('today', start: today, completed: true),
      makeItem('tomorrow', start: tomorrow),
    ]);
    await pumpHome(tester, repo);
    expect(pinnedCards(tester).first.item.id, 'tomorrow');

    // 取消完成 → 「今天」重新置顶
    await repo.setCompleted('today', false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(pinnedCards(tester).length, 2);

    await tester.pumpAndSettle();
    expect(pinnedCards(tester).length, 1);
    expect(pinnedCards(tester).first.item.id, 'today');
  });

  testWidgets('置顶不变时不触发切换动画', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final tomorrow = today.add(const Duration(days: 1));
    final repo = FakeScheduleRepository([
      makeItem('today', start: today),
      makeItem('tomorrow', start: tomorrow),
    ]);
    await pumpHome(tester, repo);

    // 标记非置顶的那条完成：置顶仍是 today，不应出现交叉过渡
    await repo.setCompleted('tomorrow', true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(pinnedCards(tester).length, 1);
    expect(pinnedCards(tester).first.item.id, 'today');
    await tester.pumpAndSettle();
  });
}
