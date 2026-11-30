import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/llm_channel.dart';
import '../models/schedule_item.dart';

/// 轻量 SQLite 封装（sqflite，无需代码生成）
class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'tasks_flutter.db');
    _db = await openDatabase(
      path,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE schedules (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            start_time INTEGER,
            end_time INTEGER,
            location TEXT,
            description TEXT,
            source_app TEXT,
            raw_text TEXT,
            confidence REAL,
            priority INTEGER NOT NULL DEFAULT 0,
            tag_id TEXT NOT NULL DEFAULT 'normal',
            completed INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER,
            deleted_at INTEGER
          )
        ''');
        await db.execute(
            'CREATE INDEX idx_schedules_start ON schedules(start_time)');
        await db.execute('''
          CREATE TABLE llm_channels (
            id TEXT PRIMARY KEY,
            name TEXT,
            protocol TEXT,
            base_url TEXT,
            api_key TEXT,
            headers TEXT,
            models TEXT,
            selected_model TEXT
          )
        ''');
        await db.execute(
            'CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT)');
      },
      onUpgrade: (db, oldV, newV) async {
        if (oldV < 2) {
          await db.execute(
              'CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT)');
        }
        if (oldV < 3) {
          // 日程增加「已完成」标记
          await db.execute(
              'ALTER TABLE schedules ADD COLUMN completed INTEGER NOT NULL DEFAULT 0');
        }
        if (oldV < 4) {
          // 优先级此前没有 UI（默认为「中等」且不可改），统一回落为
          // 「一般（蓝色，index 0）」；同时兜底补列，兼容更早的库结构。
          final cols = await db.rawQuery('PRAGMA table_info(schedules)');
          final hasPriority = cols.any((c) => c['name'] == 'priority');
          if (!hasPriority) {
            await db.execute(
                'ALTER TABLE schedules ADD COLUMN priority INTEGER NOT NULL DEFAULT 0');
          }
          await db.execute('UPDATE schedules SET priority = 0');
        }
        if (oldV < 5) {
          // 回收站：软删除（deleted_at 非空 = 在回收站里，可恢复 / 永久删除）
          final cols = await db.rawQuery('PRAGMA table_info(schedules)');
          final hasDeletedAt = cols.any((c) => c['name'] == 'deleted_at');
          if (!hasDeletedAt) {
            await db.execute(
                'ALTER TABLE schedules ADD COLUMN deleted_at INTEGER');
          }
        }
        if (oldV < 6) {
          // 2.15.0：优先级（priority 0/1/2）改成可自定义的标签（tag_id）。
          // 旧数据按 一般→normal / 中等→medium / 紧急→urgent 迁移，
          // priority 列保留不删（老版本回退时不至于读不了库）。
          final cols = await db.rawQuery('PRAGMA table_info(schedules)');
          if (!cols.any((c) => c['name'] == 'tag_id')) {
            await db.execute(
                "ALTER TABLE schedules ADD COLUMN tag_id TEXT NOT NULL DEFAULT 'normal'");
          }
          await db.execute(
              "UPDATE schedules SET tag_id = CASE priority "
              "WHEN 2 THEN 'urgent' WHEN 1 THEN 'medium' ELSE 'normal' END");
        }
      },
    );
    return _db!;
  }

  // ── 日程 ──
  Future<void> insertSchedule(ScheduleItem item) async {
    final d = await db;
    await d.insert('schedules', item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 主页列表：只取没进回收站的日程
  Future<List<ScheduleItem>> allSchedules() async {
    final d = await db;
    final rows = await d.query(
      'schedules',
      where: 'deleted_at IS NULL',
      orderBy: 'COALESCE(start_time, created_at) ASC',
    );
    return rows.map(ScheduleItem.fromMap).toList();
  }

  /// 回收站：最近删除的排前面
  Future<List<ScheduleItem>> trashedSchedules() async {
    final d = await db;
    final rows = await d.query(
      'schedules',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC',
    );
    return rows.map(ScheduleItem.fromMap).toList();
  }

  /// 软删除：进回收站
  Future<void> softDeleteSchedule(String id) async {
    final d = await db;
    await d.update(
      'schedules',
      {'deleted_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 从回收站恢复
  Future<void> restoreSchedule(String id) async {
    final d = await db;
    await d.update('schedules', {'deleted_at': null},
        where: 'id = ?', whereArgs: [id]);
  }

  /// 永久删除
  Future<void> deleteSchedule(String id) async {
    final d = await db;
    await d.delete('schedules', where: 'id = ?', whereArgs: [id]);
  }

  /// 清空回收站：把所有软删除的日程一次性永久删除
  Future<void> deleteAllTrashedSchedules() async {
    final d = await db;
    await d.delete('schedules', where: 'deleted_at IS NOT NULL');
  }

  /// 改一条日程的标签
  Future<void> updateScheduleTag(String tagId, String id) async {
    final d = await db;
    await d.update(
      'schedules',
      {'tag_id': tagId},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 标签被删除：把该标签下的日程统一改为另一个标签
  Future<void> reassignScheduleTag(String fromTagId, String toTagId) async {
    final d = await db;
    await d.update(
      'schedules',
      {'tag_id': toTagId},
      where: 'tag_id = ?',
      whereArgs: [fromTagId],
    );
  }

  /// 详情页编辑：更新标题 / 开始时间 / 结束时间 / 地点
  /// （时间传 null 表示「时间待定」，地点传 null 表示清空）
  Future<void> updateScheduleDetail(
    String id, {
    required String title,
    required DateTime? startTime,
    required DateTime? endTime,
    required String? location,
  }) async {
    final d = await db;
    await d.update(
      'schedules',
      {
        'title': title,
        'start_time': startTime?.millisecondsSinceEpoch,
        'end_time': endTime?.millisecondsSinceEpoch,
        'location': location,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateScheduleCompleted(String id, bool completed) async {
    final d = await db;
    await d.update(
      'schedules',
      {'completed': completed ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ── LLM 渠道 ──
  Future<void> upsertChannel(LlmChannel c) async {
    final d = await db;
    await d.insert('llm_channels', c.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<LlmChannel>> allChannels() async {
    final d = await db;
    final rows = await d.query('llm_channels');
    return rows.map(LlmChannel.fromMap).toList();
  }

  Future<void> deleteChannel(String id) async {
    final d = await db;
    await d.delete('llm_channels', where: 'id = ?', whereArgs: [id]);
  }

  // ── 设置 ──
  Future<void> setSetting(String key, String value) async {
    final d = await db;
    await d.insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> getSetting(String key) async {
    final d = await db;
    final rows =
        await d.query('settings', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }
}
