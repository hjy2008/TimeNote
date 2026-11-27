import 'package:flutter/foundation.dart';

import '../../services/notifications/schedule_notifier.dart';
import '../local/app_database.dart';
import '../models/schedule_item.dart';

/// 日程仓库：内存列表 + SQLite 持久化，变更时通知 UI
class ScheduleRepository extends ChangeNotifier {
  final AppDatabase _db;
  List<ScheduleItem> _items = const [];

  ScheduleRepository({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  List<ScheduleItem> get items => _items;

  Future<void> load() async {
    _items = await _db.allSchedules();
    notifyListeners();
  }

  Future<void> add(ScheduleItem item) async {
    // Android 通知 key 对同一 App 可能复用：同 id 且内容完全相同 → 视为重复推送
    final sameContent = _items.any((e) =>
        e.id == item.id &&
        e.title == item.title &&
        e.startTime == item.startTime &&
        e.rawText == item.rawText);
    if (sameContent) {
      await load();
      return;
    }
    // 同 id 但内容不同 → 生成新 id，避免覆盖已有日程
    final clash = _items.any((e) => e.id == item.id);
    final fixed = clash
        ? item.copyWith(id: '${item.id}-${DateTime.now().microsecondsSinceEpoch}')
        : item;
    await _db.insertSchedule(fixed);
    await load();
    // 成功落库 → 发系统通知（标题「成功添加日程」，带 紧急/中等/一般 三个按钮）
    await ScheduleNotifier.instance.notifyAdded(fixed);
  }

  Future<void> remove(String id) async {
    await _db.deleteSchedule(id);
    await load();
  }

  /// 标记 / 取消完成
  Future<void> setCompleted(String id, bool completed) async {
    await _db.updateScheduleCompleted(id, completed);
    await load();
  }

  /// 调整优先级（紧急 / 中等 / 一般）
  Future<void> setPriority(String id, SchedulePriority priority) async {
    await _db.updateSchedulePriority(priority, id);
    await load();
  }
}
