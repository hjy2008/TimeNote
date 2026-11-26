import 'package:flutter/foundation.dart';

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
    await _db.insertSchedule(item);
    await load();
  }

  Future<void> remove(String id) async {
    await _db.deleteSchedule(id);
    await load();
  }
}
