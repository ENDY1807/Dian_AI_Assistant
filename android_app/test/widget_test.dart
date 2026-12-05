import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis_app/app.dart';
import 'package:jarvis_app/core/database/local_database.dart';
import 'package:jarvis_app/core/network/connectivity_service.dart';
import 'package:jarvis_app/core/security/secure_storage_service.dart';
import 'package:jarvis_app/core/voice/voice_service.dart';
import 'package:jarvis_app/features/settings/settings_provider.dart';

class _InMemorySecureStore implements SecureKeyStore {
  final Map<String, String> _data = {};

  @override
  Future<bool> containsKey(String key) async => _data.containsKey(key);

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;
}

class _FakeLocalDatabase extends LocalDatabase {
  final Map<String, String> _settings = {};
  final List<ActivityLogEntry> _logs = [];

  @override
  Future<Map<String, String>> getAllSettings() async => Map.of(_settings);

  @override
  Future<String?> getSetting(String key) async => _settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<void> addActivityLog({
    required String source,
    required String action,
    required String status,
    String? detail,
  }) async {
    _logs.insert(
      0,
      ActivityLogEntry(
        id: _logs.length + 1,
        source: source,
        action: action,
        status: status,
        detail: detail,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<List<ActivityLogEntry>> getRecentActivityLogs({int limit = 10}) async {
    return _logs.take(limit).toList();
  }

  @override
  Future<List<ConversationRecord>> getConversations({String query = ''}) async =>
      [];

  @override
  Future<List<MemoryRecord>> getMemories({
    String category = '',
    String query = '',
  }) async =>
      [];

  @override
  Future<void> clearActivityLogs() async => _logs.clear();
}

class _FakeVoiceService extends VoiceService {
  @override
  Future<bool> initStt({void Function(String status)? onStatus}) async => false;
}

class _FakeHealthChecker extends SystemHealthChecker {
  @override
  Future<bool> hasNetworkConnection() async => true;

  @override
  Future<String> describeNetwork() async => 'Wi-Fi';

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();

  @override
  Future<ConnectionHealth> probeEndpoint(
    String rawUrl, {
    Map<String, String>? headers,
    String healthPath = '',
  }) async {
    if (rawUrl.trim().isEmpty) return ConnectionHealth.unconfigured;
    return ConnectionHealth.offline;
  }
}

void main() {
  testWidgets('DIAN AI Phase 1 dashboard and 6-tab navigation render cleanly',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localDatabaseProvider.overrideWithValue(_FakeLocalDatabase()),
          secureStorageProvider.overrideWithValue(_InMemorySecureStore()),
          healthCheckerProvider.overrideWithValue(_FakeHealthChecker()),
          voiceServiceProvider.overrideWithValue(_FakeVoiceService()),
        ],
        child: const JarvisApp(),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('DIAN AI'), findsOneWidget);
    expect(find.text('CUACA'), findsOneWidget);
    expect(find.text('LIMIT AI'), findsOneWidget);
    expect(find.text('AI Engine'), findsOneWidget);
    expect(find.text('Home Assistant'), findsOneWidget);
    expect(find.text('Dell OptiPlex 3080'), findsOneWidget);
    expect(find.text('NOTIFIKASI PC (Dell OptiPlex 3080)'), findsOneWidget);

    expect(
      ContinuousVoiceNotifier.isMuteCommand('Dian jangan mendengar dulu ya'),
      isTrue,
    );
    expect(
      ContinuousVoiceNotifier.isMuteCommand('Dian nyalain lampu kamar'),
      isFalse,
    );

    // Unconfigured services honestly show NOT SET.
    expect(find.text('NOT SET'), findsWidgets);

    // Navigate through all tabs.
    await tester.tap(find.text('Assistant'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('DIAN AI Assistant'), findsOneWidget);

    await tester.tap(find.text('Smart Home'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Smart Home Controller'), findsOneWidget);

    await tester.tap(find.text('PC Control'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('PC & Server Control'), findsOneWidget);

    await tester.tap(find.text('Memory'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Personal Memory System'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('SYSTEM SETTINGS'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -1400));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Save Configuration'), findsOneWidget);
  });
}
