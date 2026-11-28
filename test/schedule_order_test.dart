import 'package:flutter_test/flutter_test.dart';
import 'package:tasks_flutter/core/tags/app_tag.dart';
import 'package:tasks_flutter/data/models/schedule_item.dart';
import 'package:tasks_flutter/features/home/schedule_order.dart';

/// 置顶选择与过滤的纯函数单测（不依赖 widget / 数据库）。
///
/// 置顶规则：未完成里距今天最近的一条；距离相同按接收时间先后；
/// 完成一条自动顺延，取消完成后恢复。
ScheduleItem makeItem(
  String id, {
  DateTime? start,
  DateTime? created,
  bool completed = false,
  String tagId = TagCatalog.normalId,
}) {
  final createdAt = created ?? DateTime(2026, 11, 1, 9);
  return ScheduleItem(
    id: id,
    title: id,
    startTime: start,
    sourceApp: '微信',
    rawText: id,
    confidence: 1,
    createdAt: createdAt,
    completed: completed,
    tagId: tagId,
  );
}

void main() {
  // 固定「现在」：2026-11-27 21:00（周五）
  final now = DateTime(2026, 11, 27, 21, 0);
  DateTime day(int offset, {int hour = 10}) =>
      DateTime(2026, 11, 27 + offset, hour);

  group('pickPinned', () {
    test('跳过已完成：已完成最近的一条 → 展示下一条最近的未完成', () {
      final items = [
        makeItem('today-done', start: day(0), completed: true),
        makeItem('tomorrow', start: day(1)),
        makeItem('day3', start: day(3)),
      ];
      expect(pickPinned(items, now: now)?.id, 'tomorrow');
    });

    test('全部已完成 → 不置顶', () {
      final items = [
        makeItem('a', start: day(0), completed: true),
        makeItem('b', start: day(2), completed: true),
      ];
      expect(pickPinned(items, now: now), isNull);
    });

    test('空列表 → null', () {
      expect(pickPinned(const [], now: now), isNull);
    });

    test('取消完成后重新置顶（最近的未完成换了人）', () {
      final items = [
        makeItem('today', start: day(0)),
        makeItem('tomorrow', start: day(1)),
      ];
      expect(pickPinned(items, now: now)?.id, 'today');

      // 模拟「今天这条被标记完成」
      final afterDone = [
        makeItem('today', start: day(0), completed: true),
        makeItem('tomorrow', start: day(1)),
      ];
      expect(pickPinned(afterDone, now: now)?.id, 'tomorrow');
    });

    test('今天优先于明天，明天优先于后天', () {
      final items = [
        makeItem('day2', start: day(2)),
        makeItem('today', start: day(0, hour: 8)),
        makeItem('day1', start: day(1)),
      ];
      expect(pickPinned(items, now: now)?.id, 'today');
    });

    test('同距离优先未来（明天 > 昨天）', () {
      final items = [
        makeItem('yesterday', start: day(-1)),
        makeItem('tomorrow', start: day(1)),
      ];
      expect(pickPinned(items, now: now)?.id, 'tomorrow');
    });

    test('距离相同 → 按接收到消息的时间先后（先收到的优先）', () {
      final items = [
        makeItem('later', start: day(1), created: DateTime(2026, 11, 27, 9)),
        makeItem('earlier', start: day(1), created: DateTime(2026, 11, 27, 8)),
      ];
      expect(pickPinned(items, now: now)?.id, 'earlier');
    });

    test('已完成条目不影响同距离下的接收时间比较', () {
      final items = [
        makeItem('done-earliest',
            start: day(1),
            created: DateTime(2026, 11, 27, 7),
            completed: true),
        makeItem('b', start: day(1), created: DateTime(2026, 11, 27, 9)),
        makeItem('a', start: day(1), created: DateTime(2026, 11, 27, 8)),
      ];
      expect(pickPinned(items, now: now)?.id, 'a');
    });
  });

  group('按日程时间排序（2.15.0 修复）', () {
    test('有开始时间的按开始时间升序，不再按接收时间新→旧', () {
      final items = [
        makeItem('late',
            start: day(1, hour: 18), created: DateTime(2026, 11, 20)),
        makeItem('early',
            start: day(1, hour: 8), created: DateTime(2026, 11, 26)),
      ];
      expect(sortedByScheduleTime(items).map((e) => e.id), ['early', 'late']);
    });

    test('时间待定排最后，内部按接收时间早→晚', () {
      final items = [
        makeItem('no-time-2', created: DateTime(2026, 11, 26, 9)),
        makeItem('dated', start: day(0, hour: 20)),
        makeItem('no-time-1', created: DateTime(2026, 11, 26, 8)),
      ];
      expect(sortedByScheduleTime(items).map((e) => e.id),
          ['dated', 'no-time-1', 'no-time-2']);
    });

    test('开始时间相同 → 按接收时间先后，再相同按 id 稳定排序', () {
      final t = day(2, hour: 9);
      final items = [
        makeItem('b', start: t, created: DateTime(2026, 11, 27, 9)),
        makeItem('a', start: t, created: DateTime(2026, 11, 27, 9)),
        makeItem('c', start: t, created: DateTime(2026, 11, 27, 8)),
      ];
      expect(sortedByScheduleTime(items).map((e) => e.id), ['c', 'a', 'b']);
    });

    test('scheduledDayOf 只按提取出的开始时间取日期；时间待定为 null', () {
      expect(
          scheduledDayOf(
              makeItem('x', start: DateTime(2026, 12, 1, 23, 30))),
          DateTime(2026, 12, 1));
      expect(scheduledDayOf(makeItem('y')), isNull);
    });

    test('「时间待定」不参与置顶', () {
      final items = [
        makeItem('no-time', created: DateTime(2026, 11, 27, 10)),
        makeItem('tomorrow', start: day(1)),
      ];
      expect(pickPinned(items, now: now)?.id, 'tomorrow');
    });

    test('全部时间待定 → 不置顶', () {
      expect(pickPinned([makeItem('a'), makeItem('b')], now: now), isNull);
    });
  });

  group('filterSchedules', () {
    final items = [
      makeItem('u-urgent', start: day(0), tagId: TagCatalog.urgentId),
      makeItem('u-normal', start: day(1)),
      makeItem('d-medium',
          start: day(2),
          completed: true,
          tagId: TagCatalog.mediumId),
    ];

    test('两个维度都可为 null（全部）', () {
      expect(filterSchedules(items).length, 3);
    });

    test('按完成状态过滤', () {
      expect(filterSchedules(items, completed: false).map((e) => e.id),
          ['u-urgent', 'u-normal']);
      expect(filterSchedules(items, completed: true).map((e) => e.id),
          ['d-medium']);
    });

    test('按标签过滤', () {
      expect(filterSchedules(items, tagId: TagCatalog.urgentId).length, 1);
      expect(filterSchedules(items, tagId: TagCatalog.normalId).length, 1);
      expect(filterSchedules(items, tagId: TagCatalog.mediumId).length, 1);
      expect(filterSchedules(items, tagId: 'deleted-tag').length, 0);
    });

    test('完成状态 + 标签组合过滤', () {
      expect(
          filterSchedules(items,
                  completed: true, tagId: TagCatalog.mediumId)
              .map((e) => e.id),
          ['d-medium']);
      expect(
          filterSchedules(items,
                  completed: false, tagId: TagCatalog.mediumId)
              .length,
          0);
    });
  });
}
