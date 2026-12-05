import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../settings/settings_provider.dart';

class SmartDevice {
  const SmartDevice({
    required this.entityId,
    required this.domain,
    required this.name,
    required this.state,
    this.brightness,
    this.percentage,
    this.supportsBrightness = false,
    this.supportsPercentage = false,
  });

  final String entityId;
  final String domain;
  final String name;
  final String state;
  final int? brightness;
  final int? percentage;
  final bool supportsBrightness;
  final bool supportsPercentage;

  bool get isOn => state == 'on' || state == 'playing';

  factory SmartDevice.fromHomeAssistant(Map<String, dynamic> json) {
    final entityId = (json['entity_id'] ?? '') as String;
    final domain = entityId.contains('.') ? entityId.split('.').first : '';
    final attrs = (json['attributes'] as Map<String, dynamic>?) ?? {};
    final colorModes = (attrs['supported_color_modes'] as List?) ?? [];
    final brightness = attrs['brightness'] as int?;
    final percentage = attrs['percentage'] as int?;

    return SmartDevice(
      entityId: entityId,
      domain: domain,
      name: (attrs['friendly_name'] as String?) ?? entityId,
      state: (json['state'] ?? 'unknown').toString(),
      brightness: brightness,
      percentage: percentage,
      supportsBrightness:
          brightness != null || colorModes.any((m) => m != 'onoff'),
      supportsPercentage: percentage != null,
    );
  }
}

class SmartHomeState {
  const SmartHomeState({
    this.devices = const [],
    this.configured = false,
    this.errorMessage,
  });

  final List<SmartDevice> devices;
  final bool configured;
  final String? errorMessage;
}

final smartHomeProvider =
    AsyncNotifierProvider<SmartHomeNotifier, SmartHomeState>(
  SmartHomeNotifier.new,
);

/// Discovers and controls real Home Assistant devices.
class SmartHomeNotifier extends AsyncNotifier<SmartHomeState> {
  static const _supportedDomains = {
    'light',
    'fan',
    'media_player',
    'automation',
    'scene',
    'switch',
  };

  @override
  Future<SmartHomeState> build() async {
    return _fetchDevices();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = AsyncData(await _fetchDevices());
  }

  Future<SmartHomeState> _fetchDevices() async {
    final settings = await ref.read(settingsProvider.future);
    if (settings.offlineModeForced) {
      return const SmartHomeState(
        configured: true,
        errorMessage: 'Offline Mode aktif. Matikan Force Offline untuk kontrol Smart Home.',
      );
    }

    final haUrl = settings.homeAssistantUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (haUrl.isEmpty) {
      return const SmartHomeState(configured: false);
    }

    final secure = ref.read(secureStorageProvider);
    final token = (await secure.read(AppConstants.secureHomeAssistantToken)) ?? '';
    if (token.isEmpty) {
      return const SmartHomeState(
        configured: true,
        errorMessage: 'Home Assistant Long-Lived Token belum diisi di Settings.',
      );
    }

    try {
      final resp = await http.get(
        Uri.parse('$haUrl/api/states'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 6));

      if (resp.statusCode >= 400) {
        return SmartHomeState(
          configured: true,
          errorMessage: 'Home Assistant HTTP ${resp.statusCode}',
        );
      }

      final list = jsonDecode(resp.body) as List<dynamic>;
      final devices = list
          .cast<Map<String, dynamic>>()
          .map(SmartDevice.fromHomeAssistant)
          .where((d) => _supportedDomains.contains(d.domain))
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));

      return SmartHomeState(configured: true, devices: devices);
    } catch (e) {
      return SmartHomeState(
        configured: true,
        errorMessage: 'Gagal terhubung ke Home Assistant: $e',
      );
    }
  }

  Future<void> callService({
    required String domain,
    required String service,
    required String entityId,
    Map<String, dynamic>? data,
  }) async {
    final settings = await ref.read(settingsProvider.future);
    final haUrl = settings.homeAssistantUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final secure = ref.read(secureStorageProvider);
    final token = (await secure.read(AppConstants.secureHomeAssistantToken)) ?? '';
    final db = ref.read(localDatabaseProvider);

    final payload = <String, dynamic>{'entity_id': entityId, ...?data};
    final resp = await http
        .post(
          Uri.parse('$haUrl/api/services/$domain/$service'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 6));

    if (resp.statusCode >= 400) {
      throw Exception('HA Service error: HTTP ${resp.statusCode}');
    }

    await db.addActivityLog(
      source: 'SmartHome',
      action: '$domain.$service',
      status: 'OK',
      detail: entityId,
    );
    await refresh();
  }
}
