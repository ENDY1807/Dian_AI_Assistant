import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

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
  String? _cachedBaseUrl;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<String> getBaseUrl() async {
    if (_cachedBaseUrl != null) return _cachedBaseUrl!;
    final saved = await _storage.read(key: 'core_base_url');
    _cachedBaseUrl = (saved != null && saved.isNotEmpty) ? saved : _defaultBaseUrl;
    return _cachedBaseUrl!;
  }

  Future<void> setBaseUrl(String url) async {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    _cachedBaseUrl = normalized;
    await _storage.write(key: 'core_base_url', value: normalized);
  }

  Future<String?> getAccessToken() => _storage.read(key: 'access_token');
  Future<void> savePcMac(String mac) => _storage.write(key: 'pc_mac_address', value: mac);
  Future<String?> getPcMac() => _storage.read(key: 'pc_mac_address');
  Future<void> saveGeminiApiKey(String key) => _storage.write(key: 'gemini_api_key', value: key.trim());
  Future<String?> getGeminiApiKey() => _storage.read(key: 'gemini_api_key');

  Future<Map<String, String>> _headers() async {
    final token = await getAccessToken();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<dynamic> _get(String path) async {
    final base = await getBaseUrl();
    final resp = await http
        .get(Uri.parse('$base/api/v1$path'), headers: await _headers())
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) {
      throw Exception('GET $path failed (${resp.statusCode})');
    }
    if (resp.body == 'null' || resp.body.isEmpty) return null;
    return jsonDecode(resp.body);
  }

  Future<dynamic> _post(String path, [Map<String, dynamic>? body]) async {
    final base = await getBaseUrl();
    final resp = await http
        .post(
          Uri.parse('$base/api/v1$path'),
          headers: await _headers(),
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final err = jsonDecode(resp.body);
      throw Exception(err['error']?['message'] ?? err['detail']?['message'] ?? 'POST $path failed (${resp.statusCode})');
    }
    if (resp.body.isEmpty || resp.body == 'null') return null;
    return jsonDecode(resp.body);
  }

  Future<dynamic> _patch(String path, Map<String, dynamic> body) async {
    final base = await getBaseUrl();
    final resp = await http
        .patch(
          Uri.parse('$base/api/v1$path'),
          headers: await _headers(),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('PATCH $path failed (${resp.statusCode})');
    }
    return resp.body.isEmpty ? null : jsonDecode(resp.body);
  }

  Future<void> _delete(String path) async {
    final base = await getBaseUrl();
    final resp = await http
        .delete(Uri.parse('$base/api/v1$path'), headers: await _headers())
        .timeout(const Duration(seconds: 8));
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
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    final rows = jsonDecode(resp.body) as List<dynamic>;
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(rows.first as Map);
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

  // System & PC Control
  Future<Map<String, dynamic>> fetchSystemStatus() async {
    try {
      return Map<String, dynamic>.from(await _get('/system/status'));
    } catch (_) {
      final relay = await _fetchSupabaseTelemetry();
      if (relay != null) {
        return {
          'status': 'cloud_relay',
          'enabled_agents': 11,
          'total_agents': 11,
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
      return {'summary': {'total_requests': 0, 'total_prompt_tokens': 0, 'total_completion_tokens': 0}};
    }
  }

  Future<List<dynamic>> fetchModelProviders() async {
    final data = await _get('/models/providers') as Map<String, dynamic>;
    return (data['providers'] as List<dynamic>?) ?? [];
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
    } catch (e) {
      final geminiKey = await getGeminiApiKey();
      if (geminiKey == null || geminiKey.isEmpty) rethrow;
      return await _chatDirectGemini(geminiKey, content);
    }
  }

  Future<Map<String, dynamic>> _chatDirectGemini(String apiKey, String content) async {
    const models = ['gemini-3.5-flash-lite', 'gemini-3-flash-preview', 'gemini-3.5-flash'];
    for (final m in models) {
      final resp = await http
          .post(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent?key=$apiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'systemInstruction': {
                'parts': [
                  {'text': 'You are Dian AI, a calm, accurate personal AI assistant.'}
                ]
              },
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {'text': content}
                  ]
                }
              ],
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final candidates = (data['candidates'] as List<dynamic>?) ?? [];
        final parts = candidates.isNotEmpty
            ? ((candidates[0]['content']?['parts'] as List<dynamic>?) ?? [])
            : [];
        final text = parts.map((p) => p['text']?.toString() ?? '').join();
        return {'role': 'assistant', 'content': text, 'model': '$m (mobile)'};
      }
    }
    throw Exception('Unable to reach PC Core or Gemini API.');
  }

  // Voice & Calls
  Future<Map<String, dynamic>> fetchVoiceState() async =>
      Map<String, dynamic>.from(await _get('/voice/state'));

  Future<Map<String, dynamic>> setVoiceState(String state) async =>
      Map<String, dynamic>.from(await _post('/voice/state', {'state': state}));

  Future<Map<String, dynamic>?> fetchIncomingCall() async {
    try {
      final res = await _get('/calls/incoming');
      return res == null ? null : Map<String, dynamic>.from(res);
    } catch (_) {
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

  // Memory, Agents, Tasks, Notifications, Logs, Approvals, Devices, Smart Home, Research
  Future<List<dynamic>> fetchMemories() async => List<dynamic>.from(await _get('/memory'));
  Future<void> createMemory(String layer, String content) async =>
      await _post('/memory', {'layer': layer, 'content': content, 'importance_score': 0.8});
  Future<void> deleteMemory(String id) async => await _delete('/memory/$id');

  Future<List<dynamic>> fetchAgents() async => List<dynamic>.from(await _get('/agents'));
  Future<void> toggleAgent(String slug, bool enabled) async =>
      await _patch('/agents/$slug', {'is_enabled': !enabled});

  Future<List<dynamic>> fetchTasks() async => List<dynamic>.from(await _get('/tasks'));
  Future<void> createTask(String title) async =>
      await _post('/tasks', {'title': title, 'priority': 'normal'});
  Future<void> completeTask(String id) async => await _patch('/tasks/$id', {'status': 'completed'});

  Future<List<dynamic>> fetchNotifications() async => List<dynamic>.from(await _get('/notifications'));
  Future<void> ackNotification(String id) async => await _post('/notifications/$id/ack');

  Future<List<dynamic>> fetchPendingApprovals() async {
    try {
      return List<dynamic>.from(await _get('/approvals?status=pending'));
    } catch (_) {
      return [];
    }
  }
  Future<void> decideApproval(String id, String decision) async =>
      await _post('/approvals/$id/decide', {'decision': decision});

  Future<List<dynamic>> fetchDevices() async => List<dynamic>.from(await _get('/devices'));
  Future<List<dynamic>> fetchAuditLogs() async => List<dynamic>.from(await _get('/audit-logs?limit=30'));
  Future<List<dynamic>> fetchResearchReports() async => List<dynamic>.from(await _get('/research'));
  Future<List<dynamic>> fetchSmartHomeDevices() async => List<dynamic>.from(await _get('/smart-home/devices'));
}
