import '../../data/models/schedule_item.dart';

/// 日程列表的排序 / 过滤纯函数（不依赖 BuildContext，便于单元测试）。
///
/// 排序规则（2.15.0 修复「列表没按日程时间排」）：
/// 1. **严格按日程里提取出的开始时间**排序，从早到晚（升序），不再按接收时间「新→旧」；
/// 2. 没有开始时间（时间待定）的排在所有有时间的日程后面，内部按接收时间早→晚；
/// 3. 日期分组顺序：今天 → 明天 → 以后（升序），过去的日期排在后面（最近过去优先），
///    最后是「时间待定」；
/// 4. 同一天内同样按开始时间从早到晚。
///
/// 主页「最近」置顶规则：只看有开始时间的**未完成**日程，选距今天最近的一天；
/// 同距离时未来的优先于过去的，再相同按**接收到消息的时间先后**（早的优先）。

/// 日程所属的那一天（0 点）；「时间待定」返回 null
DateTime? scheduledDayOf(ScheduleItem item) {
  final t = item.startTime;
  return t == null ? null : DateTime(t.year, t.month, t.day);
}

/// 按日程时间排序：有开始时间的在前（升序）；时间待定在后（按接收时间早→晚）。
///
/// 开始时间完全相同时按接收时间（早的在前），再相同用 id 兜底，保证顺序稳定。
int compareByScheduleTime(ScheduleItem a, ScheduleItem b) {
  final ta = a.startTime;
  final tb = b.startTime;
  if (ta == null || tb == null) {
    if (ta != null) return -1; // 有时间的排在「时间待定」前面
    if (tb != null) return 1;
    final c = a.createdAt.compareTo(b.createdAt);
    if (c != 0) return c;
    return a.id.compareTo(b.id);
  }
  final c = ta.compareTo(tb);
  if (c != 0) return c;
  final byCreated = a.createdAt.compareTo(b.createdAt);
  if (byCreated != 0) return byCreated;
  return a.id.compareTo(b.id);
}

/// 返回按日程时间排好序的新列表（不修改入参）
List<ScheduleItem> sortedByScheduleTime(Iterable<ScheduleItem> items) {
  final list = items.toList()..sort(compareByScheduleTime);
  return list;
}

/// 日期距离打分：今天 0、明天 2、昨天 3、后天 4……（未来优先于等距的过去）
int _dayScore(DateTime day, DateTime today) {
  final diff = day.difference(today).inDays;
  return diff.abs() * 2 + (diff < 0 ? 1 : 0);
}

/// 从 [items] 中挑出要置顶的那一条；没有可置顶的日程时返回 null。
///
/// 「时间待定」不参与置顶：没有可排序的时间就不该占「最近」的位置。
ScheduleItem? pickPinned(List<ScheduleItem> items, {DateTime? now}) {
  final nowValue = now ?? DateTime.now();
  final today = DateTime(nowValue.year, nowValue.month, nowValue.day);

  ScheduleItem? best;
  var bestScore = 0;
  for (final it in items) {
    if (it.completed) continue;
    final day = scheduledDayOf(it);
    if (day == null) continue;
    final score = _dayScore(day, today);
    if (best == null ||
        score < bestScore ||
        (score == bestScore && _receivedEarlier(it, best))) {
      best = it;
      bestScore = score;
    }
  }
  return best;
}

/// createdAt 早的算「先收到」；时间完全一致时用 id 兜底，保证结果稳定
bool _receivedEarlier(ScheduleItem a, ScheduleItem b) {
  final cmp = a.createdAt.compareTo(b.createdAt);
  if (cmp != 0) return cmp < 0;
  return a.id.compareTo(b.id) < 0;
}

/// 完成状态 + 优先级的组合过滤（null 表示该维度不限）
List<ScheduleItem> filterSchedules(
  List<ScheduleItem> items, {
  bool? completed,
  SchedulePriority? priority,
}) {
  return items.where((e) {
    if (completed != null && e.completed != completed) return false;
    if (priority != null && e.priority != priority) return false;
    return true;
  }).toList();
}
