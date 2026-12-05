import 'package:flutter/foundation.dart';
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

/// Persisted conversation metadata for Phase 2 AI Assistant.
class ConversationRecord {
  const ConversationRecord({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ConversationRecord.fromMap(Map<String, Object?> map) {
    return ConversationRecord(
      id: map['id'] as String,
      title: map['title'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }
}

/// Persisted chat message.
class ChatMessageRecord {
  const ChatMessageRecord({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    required this.createdAt,
  });

  final String id;
  final String conversationId;
  final String role;
  final String content;
  final DateTime createdAt;

  factory ChatMessageRecord.fromMap(Map<String, Object?> map) {
    return ChatMessageRecord(
      id: map['id'] as String,
      conversationId: map['conversation_id'] as String,
      role: map['role'] as String,
      content: map['content'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }
}

/// Persisted Personal Memory entry for Phase 4.
class MemoryRecord {
  const MemoryRecord({
    required this.id,
    required this.category,
    required this.title,
    required this.content,
    this.tags = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String category;
  final String title;
  final String content;
  final String tags;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory MemoryRecord.fromMap(Map<String, Object?> map) {
    return MemoryRecord(
      id: map['id'] as String,
      category: map['category'] as String,
      title: map['title'] as String,
      content: map['content'] as String,
      tags: (map['tags'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }
}

/// Lightweight SQLite database for offline-first settings, logs, and future modules.
class LocalDatabase {
  LocalDatabase({Database? database}) : _db = database;

  Database? _db;
  final Map<String, String> _webSettings = {};
  final List<ActivityLogEntry> _webLogs = [];
  final Map<String, ConversationRecord> _webConvs = {};
  final Map<String, List<ChatMessageRecord>> _webMsgs = {};
  final Map<String, MemoryRecord> _webMemories = {};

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
    if (kIsWeb) {
      _webSettings[key] = value;
      return;
    }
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
    if (kIsWeb) return _webSettings[key];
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
    if (kIsWeb) return Map.of(_webSettings);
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
    if (kIsWeb) {
      _webLogs.insert(
        0,
        ActivityLogEntry(
          id: _webLogs.length + 1,
          source: source,
          action: action,
          status: status,
          detail: detail,
          createdAt: DateTime.now(),
        ),
      );
      if (_webLogs.length > AppConstants.maxLocalActivityLogs) {
        _webLogs.removeRange(AppConstants.maxLocalActivityLogs, _webLogs.length);
      }
      return;
    }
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
    if (kIsWeb) return _webLogs.take(limit).toList();
    final db = await open();
    final rows = await db.query(
      'activity_logs',
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    return rows.map(ActivityLogEntry.fromMap).toList();
  }

  Future<void> clearActivityLogs() async {
    if (kIsWeb) {
      _webLogs.clear();
      return;
    }
    final db = await open();
    await db.delete('activity_logs');
  }

  // --- Conversations & Messages (Phase 2) ---
  Future<void> upsertConversation(ConversationRecord conv) async {
    if (kIsWeb) {
      _webConvs[conv.id] = conv;
      return;
    }
    final db = await open();
    await db.insert(
      'conversations',
      {
        'id': conv.id,
        'title': conv.title,
        'created_at': conv.createdAt.millisecondsSinceEpoch,
        'updated_at': conv.updatedAt.millisecondsSinceEpoch,
        'is_synced': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<ConversationRecord>> getConversations({String query = ''}) async {
    if (kIsWeb) {
      final list = _webConvs.values.where((c) =>
          query.trim().isEmpty ||
          c.title.toLowerCase().contains(query.trim().toLowerCase())).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    }
    final db = await open();
    final rows = query.trim().isEmpty
        ? await db.query('conversations', orderBy: 'updated_at DESC')
        : await db.query(
            'conversations',
            where: 'title LIKE ?',
            whereArgs: ['%${query.trim()}%'],
            orderBy: 'updated_at DESC',
          );
    return rows.map(ConversationRecord.fromMap).toList();
  }

  Future<void> deleteConversation(String conversationId) async {
    if (kIsWeb) {
      _webConvs.remove(conversationId);
      _webMsgs.remove(conversationId);
      return;
    }
    final db = await open();
    await db.delete('messages',
        where: 'conversation_id = ?', whereArgs: [conversationId]);
    await db.delete('conversations',
        where: 'id = ?', whereArgs: [conversationId]);
  }

  Future<void> insertMessage(ChatMessageRecord msg) async {
    if (kIsWeb) {
      _webMsgs.putIfAbsent(msg.conversationId, () => []).add(msg);
      return;
    }
    final db = await open();
    await db.insert(
      'messages',
      {
        'id': msg.id,
        'conversation_id': msg.conversationId,
        'role': msg.role,
        'content': msg.content,
        'created_at': msg.createdAt.millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await db.update(
      'conversations',
      {'updated_at': msg.createdAt.millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [msg.conversationId],
    );
  }

  Future<List<ChatMessageRecord>> getMessages(String conversationId) async {
    if (kIsWeb) return List.of(_webMsgs[conversationId] ?? const []);
    final db = await open();
    final rows = await db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'created_at ASC',
    );
    return rows.map(ChatMessageRecord.fromMap).toList();
  }

  // --- Personal Memory System (Phase 4) ---
  static const List<String> _sensitiveKeywords = [
    'password',
    'api_key',
    'apikey',
    'secret',
    'token',
    'private_key',
  ];

  static void assertNotSensitive(String title, String content) {
    final combined = '$title $content'.toLowerCase();
    for (final kw in _sensitiveKeywords) {
      if (combined.contains(kw)) {
        throw ArgumentError(
          'Jangan menyimpan password, API key, atau token autentikasi di Memori.',
        );
      }
    }
  }

  Future<void> upsertMemory(MemoryRecord mem) async {
    assertNotSensitive(mem.title, mem.content);
    if (kIsWeb) {
      _webMemories[mem.id] = mem;
      return;
    }
    final db = await open();
    await db.insert(
      'memories',
      {
        'id': mem.id,
        'category': mem.category,
        'title': mem.title,
        'content': mem.content,
        'tags': mem.tags,
        'created_at': mem.createdAt.millisecondsSinceEpoch,
        'updated_at': mem.updatedAt.millisecondsSinceEpoch,
        'is_synced': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<MemoryRecord>> getMemories({
    String category = '',
    String query = '',
  }) async {
    if (kIsWeb) {
      return _webMemories.values.where((m) {
        final matchCat = category.trim().isEmpty || m.category == category.trim();
        final q = query.trim().toLowerCase();
        final matchQ = q.isEmpty ||
            m.title.toLowerCase().contains(q) ||
            m.content.toLowerCase().contains(q) ||
            m.tags.toLowerCase().contains(q);
        return matchCat && matchQ;
      }).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }
    final db = await open();
    final clauses = <String>[];
    final args = <Object?>[];

    if (category.trim().isNotEmpty) {
      clauses.add('category = ?');
      args.add(category.trim());
    }
    if (query.trim().isNotEmpty) {
      final like = '%${query.trim()}%';
      clauses.add('(title LIKE ? OR content LIKE ? OR tags LIKE ?)');
      args.addAll([like, like, like]);
    }

    final rows = await db.query(
      'memories',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updated_at DESC',
    );
    return rows.map(MemoryRecord.fromMap).toList();
  }

  Future<void> deleteMemory(String id) async {
    if (kIsWeb) {
      _webMemories.remove(id);
      return;
    }
    final db = await open();
    await db.delete('memories', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
