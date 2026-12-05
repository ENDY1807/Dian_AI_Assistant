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
}
