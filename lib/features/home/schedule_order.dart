import '../../data/models/schedule_item.dart';

/// 日程列表的排序 / 过滤纯函数（不依赖 BuildContext，便于单元测试）。
///
/// 主页「最近」置顶规则：
/// 1. 只看**未完成**的日程（完成一条就顺延给下一条最近的）；
/// 2. 按「距今天数」最近，同距离时未来的优先于过去的；
/// 3. 距离相同再按**接收到消息的时间先后**（createdAt 早的优先）。

/// 只保留日期部分（补零到当天 0 点）
DateTime dayKeyOf(ScheduleItem item) {
  final t = item.startTime ?? item.createdAt;
  return DateTime(t.year, t.month, t.day);
}

/// 日期距离打分：今天 0、明天 2、昨天 3、后天 4……（未来优先于等距的过去）
int _dayScore(DateTime day, DateTime today) {
  final diff = day.difference(today).inDays;
  return diff.abs() * 2 + (diff < 0 ? 1 : 0);
}

/// 从 [items] 中挑出要置顶的那一条；没有未完成的日程时返回 null。
ScheduleItem? pickPinned(List<ScheduleItem> items, {DateTime? now}) {
  final nowValue = now ?? DateTime.now();
  final today = DateTime(nowValue.year, nowValue.month, nowValue.day);

  ScheduleItem? best;
  var bestScore = 0;
  for (final it in items) {
    if (it.completed) continue;
    final score = _dayScore(dayKeyOf(it), today);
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
