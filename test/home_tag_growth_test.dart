import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/app_settings.dart';
import 'package:tasks_flutter/core/tags/app_tag.dart';
import 'package:tasks_flutter/core/theme/animations.dart';
import 'package:tasks_flutter/features/home/widgets/pinned_section.dart';
import 'package:tasks_flutter/features/home/widgets/schedule_card.dart';

import 'support/test_fakes.dart';

/// 标签过滤切换时的入场动画：
/// 与「全部 / 未完成 / 已完成」一致，卡片（含「最近」置顶卡）重新
/// 播「从 0.86 倍生长到原大小 + 淡入上滑」。
void main() {
  setUp(() => AppSettings.instance.resetForTest());
  tearDown(() => AppSettings.instance.resetForTest());

  testWidgets('切换标签过滤时，置顶卡也播「生长 + 淡入」动画', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final repo = FakeScheduleRepository([
      makeItem('urgent-1',
          start: today,
          created: DateTime(2026, 1, 1),
          tagId: TagCatalog.urgentId),
      makeItem('normal-1',
          start: today.add(const Duration(hours: 1)),
          created: DateTime(2026, 1, 2)),
    ]);
    await pumpHome(tester, repo);
    expect(cardIds(tester).length, 2);

    // 切到「紧急」标签：只剩 urgent-1，且它是「最近」置顶卡
    await tester.tap(find.text('紧急'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(cardIds(tester), ['urgent-1']);
    final entry = find
        .ancestor(
            of: find.byType(PinnedSection), matching: find.byType(FadeSlideIn))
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
    // [0] 上滑平移；[1] 生长缩放（< 1 说明还在「长」）
    expect(transforms.length, greaterThanOrEqualTo(2));
    expect(transforms[1].transform.storage[0], lessThan(1.0));

    // 动画结束：恢复原大小、完全不透明
    await tester.pumpAndSettle();
    final settled = tester
        .widgetList<Opacity>(
            find.descendant(of: entry, matching: find.byType(Opacity)))
        .first;
    expect(settled.opacity, 1.0);
    expect(
        tester
            .widgetList<Transform>(
                find.descendant(of: entry, matching: find.byType(Transform)))
            .toList()[1]
            .transform
            .storage[0],
        closeTo(1.0, 0.001));

    // 切回「全部」：置顶卡与分组卡都重新生长出现
    await tester.tap(find.text('全部'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(cardIds(tester).length, 2);

    final pinnedEntry = find
        .ancestor(
            of: find.byType(PinnedSection), matching: find.byType(FadeSlideIn))
        .first;
    expect(
        tester
            .widgetList<Transform>(find.descendant(
                of: pinnedEntry, matching: find.byType(Transform)))
            .toList()[1]
            .transform
            .storage[0],
        lessThan(1.0));

    final plainEntry = find
        .ancestor(
            of: find.byType(ScheduleCard).last,
            matching: find.byType(FadeSlideIn))
        .first;
    expect(
        tester
            .widgetList<Transform>(find.descendant(
                of: plainEntry, matching: find.byType(Transform)))
            .toList()[1]
            .transform
            .storage[0],
        lessThan(1.0));

    await tester.pumpAndSettle();
    // 入场延时 Timer：多推一会儿避免 "Pending timers"
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
  });
}
