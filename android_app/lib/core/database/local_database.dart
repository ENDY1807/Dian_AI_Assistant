import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../constants/app_constants.dart';

/// Represents a persisted local system or user activity entry.
class ActivityLogEntry {
  const ActivityLogEntry({
    this.id,
    required this.source,
    required this.action,
    required this.status,
    this.detail,
    required this.createdAt,
  });

  final int? id;
  final String source;
  final String action;
  final String status;
  final String? detail;
  final DateTime createdAt;

  factory ActivityLogEntry.fromMap(Map<String, Object?> map) {
    return ActivityLogEntry(
      id: map['id'] as int?,
      source: map['source'] as String,
      action: map['action'] as String,
      status: map['status'] as String,
      detail: map['detail'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }
}

/// Lightweight SQLite database for offline-first settings, logs, and future modules.
class LocalDatabase {
  LocalDatabase({Database? database}) : _db = database;

  Database? _db;

  /// Opens (or returns) the SQLite database. Accepts an explicit [dbPath] for testing.
  Future<Database> open({String? dbPath}) async {
    if (_db != null && _db!.isOpen) {
      return _db!;
    }
    final resolvedPath = dbPath ??
        p.join(await getDatabasesPath(), AppConstants.databaseName);

    _db = await openDatabase(
      resolvedPath,
      version: AppConstants.databaseVersion,
      onCreate: (db, version) async => _createSchema(db),
    );
    return _db!;
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS activity_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source TEXT NOT NULL,
        action TEXT NOT NULL,
        status TEXT NOT NULL,
        detail TEXT,
        created_at INTEGER NOT NULL
      )
    ''');

    // Schema reserved for Phase 2 (AI Assistant) & Phase 4 (Personal Memory)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        tool_calls_json TEXT,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS memories (
        id TEXT PRIMARY KEY,
        category TEXT NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        tags TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> setSetting(String key, String value) async {
    final db = await open();
    await db.insert(
      'app_settings',
      {
        'key': key,
        'value': value,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getSetting(String key) async {
    final db = await open();
    final rows = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<Map<String, String>> getAllSettings() async {
    final db = await open();
    final rows = await db.query('app_settings');
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  Future<void> addActivityLog({
    required String source,
    required String action,
    required String status,
    String? detail,
  }) async {
    final db = await open();
    await db.insert('activity_logs', {
      'source': source,
      'action': action,
      'status': status,
      'detail': detail,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });

    // Keep storage bounded for 3 GB RAM / 64 GB storage target (Redmi 9A).
    await db.rawDelete('''
      DELETE FROM activity_logs
      WHERE id NOT IN (
        SELECT id FROM activity_logs
        ORDER BY created_at DESC, id DESC
        LIMIT ?
      )
    ''', [AppConstants.maxLocalActivityLogs]);
  }

  Future<List<ActivityLogEntry>> getRecentActivityLogs({int limit = 10}) async {
    final db = await open();
    final rows = await db.query(
      'activity_logs',
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    return rows.map(ActivityLogEntry.fromMap).toList();
  }

  Future<void> clearActivityLogs() async {
    final db = await open();
    await db.delete('activity_logs');
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
