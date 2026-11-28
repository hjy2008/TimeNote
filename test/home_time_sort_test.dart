import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';

import 'support/test_fakes.dart';

/// 主页列表排序回归（2.15.0 修复）：严格按日程里提取出的开始时间升序——
/// 置顶「最近」之后：今天 → 明天 → 以后 → 过去的日期（最近过去优先）→ 时间待定；
/// 同一天内从早到晚。
void main() {
  ScheduleItem item(String id, DateTime? start,
      {DateTime? created, bool completed = false}) {
    return ScheduleItem(
      id: id,
      title: id,
      startTime: start,
      sourceApp: '微信',
      rawText: id,
      confidence: 1,
      createdAt: created ?? DateTime(2026, 1, 1),
      completed: completed,
    );
  }

  testWidgets('主页按日程时间升序分组，时间待定放最后', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final repo = FakeScheduleRepository([
      item('next-week', today.add(const Duration(days: 7, hours: 9))),
      item('tomorrow-late', today.add(const Duration(days: 1, hours: 18))),
      item('tomorrow-early', today.add(const Duration(days: 1, hours: 8))),
      item('yesterday', today.subtract(const Duration(hours: 3))),
      item('no-time', null),
      item('today-late', today.add(const Duration(hours: 23))),
      item('today-early', today.add(const Duration(hours: 1))),
    ]);

    await pumpHome(tester, repo);

    // 置顶是距今天最近的一条（两条今天的按接收时间/id 兜底 → today-early）
    expect(cardIds(tester), [
      'today-early',
      'today-late',
      'tomorrow-early',
      'tomorrow-late',
      'next-week',
      'yesterday',
      'no-time',
    ]);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('明天'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    // 分组标题 + 时间待定卡片的「时间待定」各一个
    expect(find.text('时间待定'), findsNWidgets(2));
  });

  testWidgets('同一开始时间按接收时间早→晚，组内不再「新→旧」', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final nine = today.add(const Duration(hours: 9));
    final repo = FakeScheduleRepository([
      item('late', today.add(const Duration(hours: 15)),
          created: DateTime(2026, 1, 3)),
      item('nine-b', nine, created: DateTime(2026, 1, 2)),
      item('nine-a', nine, created: DateTime(2026, 1, 1)),
    ]);

    await pumpHome(tester, repo);
    expect(cardIds(tester), ['nine-a', 'nine-b', 'late']);
  });
}
