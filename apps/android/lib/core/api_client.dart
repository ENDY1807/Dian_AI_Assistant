import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class DianApiClient {
  DianApiClient({
    required String baseUrl,
    this.supabaseUrl = const String.fromEnvironment(
      'SUPABASE_URL',
      defaultValue: 'https://djphnoedgbjrufbbcgzh.supabase.co',
    ),
    this.supabasePublishableKey = const String.fromEnvironment(
      'SUPABASE_PUBLISHABLE_KEY',
      defaultValue: 'sb_publishable_eGR9mxKY-MXvVQzn8iyRFA_66XMovmH',
    ),
  }) : _defaultBaseUrl = baseUrl;

  final String _defaultBaseUrl;
  final String supabaseUrl;
  final String supabasePublishableKey;
  DateTime? _coreDownUntil;
  Map<String, dynamic>? _cachedTelemetry;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  bool get _shouldSkipCore =>
      _coreDownUntil != null && DateTime.now().isBefore(_coreDownUntil!);

  void _markCoreDown() {
    _coreDownUntil = DateTime.now().add(const Duration(seconds: 30));
  }

  Future<String> getBaseUrl() async => _defaultBaseUrl;
  Future<String?> getAccessToken() => _storage.read(key: 'access_token');
  Future<void> savePcMac(String mac) => _storage.write(key: 'pc_mac_address', value: mac);
  Future<String?> getPcMac() => _storage.read(key: 'pc_mac_address');

  Future<Map<String, String>> _headers() async {
    final token = await getAccessToken();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<dynamic> _get(String path) async {
    if (_shouldSkipCore) throw Exception('Core offline');
    try {
      final resp = await http
          .get(Uri.parse('$_defaultBaseUrl/api/v1$path'), headers: await _headers())
          .timeout(const Duration(seconds: 2));
      if (resp.statusCode != 200) throw Exception('GET $path (${resp.statusCode})');
      if (resp.body == 'null' || resp.body.isEmpty) return null;
      return jsonDecode(resp.body);
    } catch (e) {
      _markCoreDown();
      rethrow;
    }
  }

  Future<dynamic> _post(String path, [Map<String, dynamic>? body]) async {
    if (_shouldSkipCore) throw Exception('Core offline');
    try {
      final resp = await http
          .post(
            Uri.parse('$_defaultBaseUrl/api/v1$path'),
            headers: await _headers(),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(const Duration(seconds: 2));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final err = jsonDecode(resp.body);
        throw Exception(err['error']?['message'] ?? err['detail']?['message'] ?? 'POST $path (${resp.statusCode})');
      }
      if (resp.body.isEmpty || resp.body == 'null') return null;
      return jsonDecode(resp.body);
    } catch (e) {
      _markCoreDown();
      rethrow;
    }
  }

  Future<dynamic> _patch(String path, Map<String, dynamic> body) async {
    if (_shouldSkipCore) throw Exception('Core offline');
    final resp = await http
        .patch(
          Uri.parse('$_defaultBaseUrl/api/v1$path'),
          headers: await _headers(),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 3));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('PATCH $path failed (${resp.statusCode})');
    }
    return resp.body.isEmpty ? null : jsonDecode(resp.body);
  }

  Future<void> _delete(String path) async {
    if (_shouldSkipCore) throw Exception('Core offline');
    final resp = await http
        .delete(Uri.parse('$_defaultBaseUrl/api/v1$path'), headers: await _headers())
        .timeout(const Duration(seconds: 3));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('DELETE $path failed (${resp.statusCode})');
    }
  }

  Map<String, String> get _supabaseHeaders => {
        'apikey': supabasePublishableKey,
        'Authorization': 'Bearer $supabasePublishableKey',
        'Content-Type': 'application/json',
      };

  Future<Map<String, dynamic>?> _fetchSupabaseTelemetry() async {
    if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) return null;
    final resp = await http
        .get(
          Uri.parse('$supabaseUrl/rest/v1/pc_telemetry?id=eq.default&limit=1'),
          headers: _supabaseHeaders,
        )
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) return null;
    final rows = jsonDecode(resp.body) as List<dynamic>;
    if (rows.isEmpty) return null;
    _cachedTelemetry = Map<String, dynamic>.from(rows.first as Map);
    return _cachedTelemetry;
  }

  Future<Map<String, dynamic>> _getSnapshot() async {
    final telemetry = await _fetchSupabaseTelemetry() ?? _cachedTelemetry;
    final snap = telemetry?['snapshot_json'];
    if (snap is Map) return Map<String, dynamic>.from(snap);
    return {};
  }

  Future<void> _queueSupabaseCommand(String commandType, Map<String, dynamic> payload) async {
    final resp = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/pc_commands'),
          headers: _supabaseHeaders,
          body: jsonEncode({
            'command_type': commandType,
            'payload': payload,
            'status': 'pending',
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Supabase relay command failed (${resp.statusCode})');
    }
  }

  // Daily Chat History Persistence (per day: YYYY-MM-DD)
  Future<Map<String, List<Map<String, String>>>> loadDailyChatHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('dian_daily_chat_history');
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return decoded.map(
      (date, list) => MapEntry(
        date,
        (list as List<dynamic>)
            .map((e) => Map<String, String>.from(e as Map))
            .toList(),
      ),
    );
  }

  Future<void> saveDailyChatMessage(String dateKey, Map<String, String> message) async {
    final prefs = await SharedPreferences.getInstance();
    final history = await loadDailyChatHistory();
    final dayList = history[dateKey] ?? <Map<String, String>>[];
    dayList.add(message);
    history[dateKey] = dayList;
    await prefs.setString('dian_daily_chat_history', jsonEncode(history));
  }

  // System & PC Control
  Future<Map<String, dynamic>> fetchSystemStatus() async {
    try {
      return Map<String, dynamic>.from(await _get('/system/status'));
    } catch (_) {
      final relay = await _fetchSupabaseTelemetry();
      if (relay != null) {
        final snap = await _getSnapshot();
        final agents = (snap['agents'] as List<dynamic>?) ?? [];
        final enabled = agents.where((a) => a['is_enabled'] == true).length;
        return {
          'status': 'cloud_relay',
          'enabled_agents': agents.isNotEmpty ? enabled : 11,
          'total_agents': agents.isNotEmpty ? agents.length : 11,
          'emergency_stop': relay['emergency_stop'] == true,
        };
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> toggleEmergencyStop(bool active) async =>
      Map<String, dynamic>.from(await _post('/system/emergency-stop', {'active': active, 'reason': 'Android App'}));

  Future<Map<String, dynamic>> fetchPcMetrics() async {
    try {
      return Map<String, dynamic>.from(await _get('/pc/metrics'));
    } catch (_) {
      final relay = await _fetchSupabaseTelemetry();
      if (relay != null) return relay;
      rethrow;
    }
  }

  Future<void> sendPcPower(String action) async {
    try {
      await _post('/pc/power', {'action': action, 'confirmed': true});
    } catch (_) {
      await _queueSupabaseCommand('power', {'action': action});
    }
  }

  Future<void> cancelShutdown() async {
    try {
      await _post('/pc/cancel-shutdown');
    } catch (_) {
      await _queueSupabaseCommand('cancel_shutdown', {});
    }
  }

  Future<void> runPcAction(String action, [String target = '', int dx = 0, int dy = 0]) async {
    try {
      await _post('/pc/action', {'action': action, 'target': target, 'dx': dx, 'dy': dy});
    } catch (_) {
      await _queueSupabaseCommand('pc_action', {'action': action, 'target': target, 'dx': dx, 'dy': dy});
    }
  }

  Future<Map<String, dynamic>> fetchPcAppsAndWindows() async {
    try {
      return Map<String, dynamic>.from(await _get('/pc/apps'));
    } catch (_) {
      final snap = await _getSnapshot();
      return {
        'apps': List<dynamic>.from(snap['pc_apps'] as List? ?? []),
        'open_windows': List<dynamic>.from(snap['open_windows'] as List? ?? []),
      };
    }
  }

  Future<void> wakeOnLanViaCore(String macAddress) async {
    try {
      await _post('/pc/wake', {'mac_address': macAddress});
    } catch (_) {
      await _queueSupabaseCommand('wake', {'mac_address': macAddress});
    }
  }

  /// Sends a 102-byte Wake-on-LAN magic packet directly over local Wi-Fi/LAN UDP broadcast.
  Future<void> sendWakeOnLanLocal(
    String macAddress, {
    String broadcastIp = '255.255.255.255',
    int port = 9,
  }) async {
    final clean = macAddress.replaceAll(RegExp(r'[:\-]'), '');
    if (clean.length != 12) {
      throw Exception('Invalid MAC address format. Expected AA:BB:CC:DD:EE:FF');
    }
    final macBytes = <int>[
      for (var i = 0; i < 12; i += 2) int.parse(clean.substring(i, i + 2), radix: 16),
    ];
    final packet = <int>[
      ...List<int>.filled(6, 0xFF),
      for (var i = 0; i < 16; i++) ...macBytes,
    ];
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    socket.send(packet, InternetAddress(broadcastIp), port);
    socket.close();
  }

  // AI Models & Chat
  Future<Map<String, dynamic>> fetchModelUsage() async {
    try {
      return Map<String, dynamic>.from(await _get('/models/usage'));
    } catch (_) {
      final snap = await _getSnapshot();
      final usage = snap['usage'];
      if (usage is Map) return Map<String, dynamic>.from(usage);
      return {'summary': {'total_requests': 0, 'total_prompt_tokens': 0, 'total_completion_tokens': 0}};
    }
  }

  Future<List<dynamic>> fetchModelProviders() async {
    try {
      final data = await _get('/models/providers') as Map<String, dynamic>;
      return (data['providers'] as List<dynamic>?) ?? [];
    } catch (_) {
      return [
        {'provider': 'gemini', 'status': 'connected', 'default_model': 'gemini-3.5-flash-lite'}
      ];
    }
  }

  Future<String> createConversation(String title) async {
    final data = await _post('/chat/conversations', {'title': title}) as Map<String, dynamic>;
    return data['id'] as String;
  }

  Future<Map<String, dynamic>> sendChatMessage(String conversationId, String content) async {
    try {
      return Map<String, dynamic>.from(
        await _post('/chat/conversations/$conversationId/messages', {'content': content}),
      );
    } catch (_) {
      return await _chatViaSupabaseRelay(content);
    }
  }

  Future<Map<String, dynamic>> _chatViaSupabaseRelay(String content) async {
    final insertResp = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/pc_commands'),
          headers: {..._supabaseHeaders, 'Prefer': 'return=representation'},
          body: jsonEncode({
            'command_type': 'ai_chat',
            'payload': {'message': content},
            'status': 'pending',
          }),
        )
        .timeout(const Duration(seconds: 8));

    if (insertResp.statusCode < 200 || insertResp.statusCode >= 300) {
      throw Exception('Cloud relay unavailable (${insertResp.statusCode}). Run 0003_supabase_relay.sql in Supabase.');
    }

    final rows = jsonDecode(insertResp.body) as List<dynamic>;
    final cmdId = rows.first['id'] as String;

    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final poll = await http
          .get(
            Uri.parse('$supabaseUrl/rest/v1/pc_commands?id=eq.$cmdId&limit=1'),
            headers: _supabaseHeaders,
          )
          .timeout(const Duration(seconds: 6));
      if (poll.statusCode == 200) {
        final list = jsonDecode(poll.body) as List<dynamic>;
        if (list.isNotEmpty) {
          final row = list.first as Map<String, dynamic>;
          if (row['status'] == 'executed') {
            final res = (row['result'] as Map<String, dynamic>?) ?? {};
            return {
              'role': 'assistant',
              'content': res['reply']?.toString() ?? '',
              'model': res['model']?.toString() ?? 'gemini',
            };
          }
          if (row['status'] == 'failed') {
            final res = (row['result'] as Map<String, dynamic>?) ?? {};
            throw Exception(res['error']?.toString() ?? 'AI chat failed');
          }
        }
      }
    }
    throw Exception('PC Core did not respond in time. Ensure PC Core is running.');
  }

  // Voice & Calls
  Future<Map<String, dynamic>> fetchVoiceState() async {
    try {
      return Map<String, dynamic>.from(await _get('/voice/state'));
    } catch (_) {
      return {'state': 'idle', 'profile': {'wake_word': 'Dian wake up'}};
    }
  }

  Future<Map<String, dynamic>> setVoiceState(String state) async =>
      Map<String, dynamic>.from(await _post('/voice/state', {'state': state}));

  Future<Map<String, dynamic>?> fetchIncomingCall() async {
    try {
      final res = await _get('/calls/incoming');
      return res == null ? null : Map<String, dynamic>.from(res);
    } catch (_) {
      final snap = await _getSnapshot();
      final inc = snap['incoming_call'];
      if (inc is Map) return Map<String, dynamic>.from(inc);
      return null;
    }
  }

  Future<Map<String, dynamic>> triggerTestCall() async =>
      Map<String, dynamic>.from(await _post('/calls/outbound', {
        'message': 'Ada informasi penting yang perlu perhatian Anda sekarang.',
        'override_quiet_hours': true,
      }));

  Future<Map<String, dynamic>> respondToCall(String callId, String action) async =>
      Map<String, dynamic>.from(await _post('/calls/$callId/respond', {'action': action}));

  // Snapshot-backed menus (work both locally & over Supabase Cloud Relay)
  Future<List<dynamic>> fetchMemories() async {
    try {
      return List<dynamic>.from(await _get('/memory'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['memories'] as List? ?? []);
    }
  }

  Future<void> createMemory(String layer, String content) async {
    try {
      await _post('/memory', {'layer': layer, 'content': content, 'importance_score': 0.9});
    } catch (_) {
      await _queueSupabaseCommand('add_memory', {'layer': layer, 'content': content});
    }
  }

  Future<void> deleteMemory(String id) async => await _delete('/memory/$id');

  Future<List<dynamic>> fetchAgents() async {
    try {
      return List<dynamic>.from(await _get('/agents'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['agents'] as List? ?? []);
    }
  }

  Future<void> updateAgent(String slug, {bool? isEnabled, List<String>? allowedScopes}) async {
    final body = <String, dynamic>{
      if (isEnabled != null) 'is_enabled': isEnabled,
      if (allowedScopes != null) 'allowed_scopes': allowedScopes,
    };
    try {
      await _patch('/agents/$slug', body);
    } catch (_) {
      await _queueSupabaseCommand('update_agent', {'slug': slug, ...body});
    }
  }

  Future<void> toggleAgent(String slug, bool enabled) async =>
      await updateAgent(slug, isEnabled: !enabled);

  Future<void> registerDevice(String name, String deviceType, String platform) async {
    try {
      await _post('/devices/register', {
        'name': name,
        'device_type': deviceType,
        'platform': platform,
        'fingerprint': '${deviceType}_${name}_${DateTime.now().millisecondsSinceEpoch}',
      });
    } catch (_) {
      await _queueSupabaseCommand('add_device', {
        'name': name,
        'device_type': deviceType,
        'platform': platform,
      });
    }
  }

  Future<List<dynamic>> fetchCustomModels() async {
    try {
      return List<dynamic>.from(await _get('/models/custom'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['custom_models'] as List? ?? []);
    }
  }

  Future<void> addCustomModel({
    required String name,
    required String baseUrl,
    required String apiKey,
    required String modelId,
    required String assignedAgent,
  }) async {
    final body = {
      'name': name,
      'base_url': baseUrl,
      'api_key': apiKey,
      'model_id': modelId,
      'assigned_agent': assignedAgent,
    };
    try {
      await _post('/models/custom', body);
    } catch (_) {
      await _queueSupabaseCommand('add_custom_model', body);
    }
  }

  Future<void> deleteCustomModel(String id) async => await _delete('/models/custom/$id');

  Future<List<dynamic>> fetchTasks() async {
    try {
      return List<dynamic>.from(await _get('/tasks'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['tasks'] as List? ?? []);
    }
  }

  Future<void> createTask(String title) async =>
      await _post('/tasks', {'title': title, 'priority': 'normal'});
  Future<void> completeTask(String id) async => await _patch('/tasks/$id', {'status': 'completed'});

  Future<List<dynamic>> fetchNotifications() async {
    try {
      return List<dynamic>.from(await _get('/notifications'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['notifications'] as List? ?? []);
    }
  }

  Future<void> ackNotification(String id) async => await _post('/notifications/$id/ack');

  Future<List<dynamic>> fetchPendingApprovals() async {
    try {
      return List<dynamic>.from(await _get('/approvals?status=pending'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['pending_approvals'] as List? ?? []);
    }
  }

  Future<void> decideApproval(String id, String decision) async {
    try {
      await _post('/approvals/$id/decide', {'decision': decision});
    } catch (_) {
      await _queueSupabaseCommand('decide_approval', {'id': id, 'decision': decision});
    }
  }

  Future<List<dynamic>> fetchDevices() async {
    try {
      return List<dynamic>.from(await _get('/devices'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['devices'] as List? ?? []);
    }
  }

  Future<List<dynamic>> fetchAuditLogs() async {
    try {
      return List<dynamic>.from(await _get('/audit-logs?limit=30'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['logs'] as List? ?? []);
    }
  }

  Future<List<dynamic>> fetchResearchReports() async {
    try {
      return List<dynamic>.from(await _get('/research'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['research'] as List? ?? []);
    }
  }

  Future<List<dynamic>> fetchSmartHomeDevices() async {
    try {
      return List<dynamic>.from(await _get('/smart-home/devices'));
    } catch (_) {
      return List<dynamic>.from((await _getSnapshot())['smart_home'] as List? ?? []);
    }
  }
}
