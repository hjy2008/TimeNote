import 'package:flutter/foundation.dart';

import '../../services/notifications/schedule_notifier.dart';
import '../local/app_database.dart';
import '../models/schedule_item.dart';

/// 日程仓库：内存列表 + SQLite 持久化，变更时通知 UI
class ScheduleRepository extends ChangeNotifier {
  final AppDatabase _db;
  List<ScheduleItem> _items = const [];
  List<ScheduleItem> _trashed = const [];

  ScheduleRepository({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  List<ScheduleItem> get items => _items;

  /// 回收站里的日程（最近删除的在前）
  List<ScheduleItem> get trashed => _trashed;

  Future<void> load() async {
    _items = await _db.allSchedules();
    notifyListeners();
  }

  /// 读取回收站列表
  Future<void> loadTrash() async {
    _trashed = await _db.trashedSchedules();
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
    // 成功落库 → 发系统通知（标题「成功添加日程」，带默认标签的快捷按钮）
    await ScheduleNotifier.instance.notifyAdded(fixed);
  }

  /// 删除 = 软删除，先进回收站（可恢复 / 永久删除）
  Future<void> remove(String id) async {
    await _db.softDeleteSchedule(id);
    await load();
    await loadTrash();
  }

  /// 从回收站恢复回主页列表
  Future<void> restore(String id) async {
    await _db.restoreSchedule(id);
    await load();
    await loadTrash();
  }

  /// 从回收站永久删除（不可恢复）
  Future<void> purge(String id) async {
    await _db.deleteSchedule(id);
    await loadTrash();
  }

  /// 清空回收站：全部永久删除（不可恢复）
  Future<void> purgeAll() async {
    await _db.deleteAllTrashedSchedules();
    await loadTrash();
  }

  /// 标记 / 取消完成
  Future<void> setCompleted(String id, bool completed) async {
    await _db.updateScheduleCompleted(id, completed);
    await load();
  }

  /// 调整标签（2.15.0 起取代原「优先级」三档）
  Future<void> setTag(String id, String tagId) async {
    await _db.updateScheduleTag(tagId, id);
    await load();
  }

  /// 详情页编辑：改标题 / 时间 / 地点（时间为 null = 时间待定，地点 null = 清空）
  Future<void> updateDetail(
    String id, {
    required String title,
    required DateTime? startTime,
    required DateTime? endTime,
    required String? location,
  }) async {
    await _db.updateScheduleDetail(
      id,
      title: title,
      startTime: startTime,
      endTime: endTime,
      location: location,
    );
    await load();
  }

  /// 标签被删除：把该标签下的日程统一改到 [toTagId]（通常是默认标签）
  Future<void> reassignTag(String fromTagId, String toTagId) async {
    await _db.reassignScheduleTag(fromTagId, toTagId);
    await load();
  }
}
