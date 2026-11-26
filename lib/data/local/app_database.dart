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
      version: 1,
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
            priority INTEGER,
            created_at INTEGER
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

  Future<List<ScheduleItem>> allSchedules() async {
    final d = await db;
    final rows = await d.query('schedules',
        orderBy: 'COALESCE(start_time, created_at) ASC');
    return rows.map(ScheduleItem.fromMap).toList();
  }

  Future<void> deleteSchedule(String id) async {
    final d = await db;
    await d.delete('schedules', where: 'id = ?', whereArgs: [id]);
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
}
