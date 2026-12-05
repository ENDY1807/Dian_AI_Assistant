import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis_app/core/constants/app_constants.dart';
import 'package:jarvis_app/core/database/local_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalDatabase db;

  setUp(() async {
    db = LocalDatabase();
    await db.open(dbPath: inMemoryDatabasePath);
  });

  tearDown(() async {
    await db.close();
  });

  test('persists and retrieves app settings', () async {
    await db.setSetting(AppConstants.keyBackendUrl, 'https://100.64.0.1:8000');
    await db.setSetting(AppConstants.keyLowRamMode, 'true');

    final url = await db.getSetting(AppConstants.keyBackendUrl);
    final all = await db.getAllSettings();

    expect(url, 'https://100.64.0.1:8000');
    expect(all[AppConstants.keyLowRamMode], 'true');
  });

  test('logs activity and prunes beyond maxLocalActivityLogs', () async {
    for (var i = 0; i < AppConstants.maxLocalActivityLogs + 15; i++) {
      await db.addActivityLog(
        source: 'Test',
        action: 'Action $i',
        status: 'OK',
      );
    }

    final logs = await db.getRecentActivityLogs(limit: 200);
    expect(logs.length, AppConstants.maxLocalActivityLogs);
    expect(logs.first.action, 'Action ${AppConstants.maxLocalActivityLogs + 14}');

    await db.clearActivityLogs();
    final afterClear = await db.getRecentActivityLogs();
    expect(afterClear, isEmpty);
  });

  test('manages conversations and messages offline', () async {
    final now = DateTime.now();
    await db.upsertConversation(
      ConversationRecord(
        id: 'c1',
        title: 'Cek PC',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await db.insertMessage(
      ChatMessageRecord(
        id: 'm1',
        conversationId: 'c1',
        role: 'user',
        content: 'Dian, PC gw nyala nggak?',
        createdAt: now,
      ),
    );

    final convs = await db.getConversations(query: 'Cek');
    expect(convs.length, 1);
    final msgs = await db.getMessages('c1');
    expect(msgs.length, 1);
    expect(msgs.first.content, 'Dian, PC gw nyala nggak?');

    await db.deleteConversation('c1');
    expect(await db.getConversations(), isEmpty);
  });

  test('stores memories and rejects sensitive credentials', () async {
    final now = DateTime.now();
    await db.upsertMemory(
      MemoryRecord(
        id: 'mem1',
        category: 'Preferences',
        title: 'Bahasa utama',
        content: 'Gunakan Bahasa Indonesia santai',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final list = await db.getMemories(category: 'Preferences');
    expect(list.length, 1);

    expect(
      () => db.upsertMemory(
        MemoryRecord(
          id: 'mem2',
          category: 'Notes',
          title: 'My WiFi password',
          content: '12345678',
          createdAt: now,
          updatedAt: now,
        ),
      ),
      throwsArgumentError,
    );
  });
}
