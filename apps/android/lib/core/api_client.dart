import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class DianApiClient {
  DianApiClient({required this.baseUrl});

  final String baseUrl;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<String?> getAccessToken() => _storage.read(key: 'access_token');

  Future<Map<String, String>> _headers() async {
    final token = await getAccessToken();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>> fetchSystemStatus() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/api/v1/system/status'),
      headers: await _headers(),
    );
    if (resp.statusCode != 200) {
      throw Exception('Failed to load status (${resp.statusCode})');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<List<dynamic>> fetchPendingApprovals() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/api/v1/approvals?status=pending'),
      headers: await _headers(),
    );
    if (resp.statusCode != 200) throw Exception('Failed to load approvals');
    return jsonDecode(resp.body) as List<dynamic>;
  }

  Future<void> decideApproval(String id, String decision) async {
    final resp = await http.post(
      Uri.parse('$baseUrl/api/v1/approvals/$id/decide'),
      headers: await _headers(),
      body: jsonEncode({'decision': decision}),
    );
    if (resp.statusCode != 200) throw Exception('Decision failed');
  }

  Future<List<dynamic>> fetchNotifications() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/api/v1/notifications'),
      headers: await _headers(),
    );
    if (resp.statusCode != 200) throw Exception('Failed to load notifications');
    return jsonDecode(resp.body) as List<dynamic>;
  }

  Future<String> createConversation(String title) async {
    final resp = await http.post(
      Uri.parse('$baseUrl/api/v1/chat/conversations'),
      headers: await _headers(),
      body: jsonEncode({'title': title}),
    );
    if (resp.statusCode != 201) throw Exception('Failed to create conversation');
    return (jsonDecode(resp.body) as Map<String, dynamic>)['id'] as String;
  }

  Future<Map<String, dynamic>> sendChatMessage(String conversationId, String content) async {
    final resp = await http.post(
      Uri.parse('$baseUrl/api/v1/chat/conversations/$conversationId/messages'),
      headers: await _headers(),
      body: jsonEncode({'content': content}),
    );
    if (resp.statusCode != 200) {
      final body = jsonDecode(resp.body);
      throw Exception(body['error']?['message'] ?? 'Chat failed (${resp.statusCode})');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<List<dynamic>> fetchMemories() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/api/v1/memory'),
      headers: await _headers(),
    );
    if (resp.statusCode != 200) throw Exception('Failed to load memories');
    return jsonDecode(resp.body) as List<dynamic>;
  }

  Future<List<dynamic>> fetchSmartHomeDevices() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/api/v1/smart-home/devices'),
      headers: await _headers(),
    );
    if (resp.statusCode != 200) throw Exception('Failed to load smart home devices');
    return jsonDecode(resp.body) as List<dynamic>;
  }

  Future<void> savePcMac(String mac) => _storage.write(key: 'pc_mac_address', value: mac);
  Future<String?> getPcMac() => _storage.read(key: 'pc_mac_address');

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

  Future<void> wakeOnLanViaCore(String macAddress) async {
    final resp = await http.post(
      Uri.parse('$baseUrl/api/v1/pc/wake'),
      headers: await _headers(),
      body: jsonEncode({'mac_address': macAddress}),
    );
    if (resp.statusCode != 200) {
      throw Exception('Core WoL failed (${resp.statusCode})');
    }
  }

  Future<Map<String, dynamic>?> fetchIncomingCall() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/api/v1/calls/incoming'),
      headers: await _headers(),
    );
    if (resp.statusCode != 200 || resp.body == 'null' || resp.body.isEmpty) {
      return null;
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> respondToCall(String callId, String action) async {
    final resp = await http.post(
      Uri.parse('$baseUrl/api/v1/calls/$callId/respond'),
      headers: await _headers(),
      body: jsonEncode({'action': action}),
    );
    if (resp.statusCode != 200) {
      throw Exception('Failed to respond to call (${resp.statusCode})');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }
}
