import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../settings/settings_provider.dart';

class RunningAppInfo {
  const RunningAppInfo({
    required this.name,
    required this.exe,
    this.title = '',
  });

  final String name;
  final String exe;
  final String title;

  factory RunningAppInfo.fromJson(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      return RunningAppInfo(
        name: (raw['name'] ?? raw['exe'] ?? '').toString(),
        exe: (raw['exe'] ?? '').toString().toLowerCase(),
        title: (raw['title'] ?? '').toString(),
      );
    }
    final s = raw.toString();
    return RunningAppInfo(name: s, exe: s.toLowerCase());
  }
}

class PcStatusState {
  const PcStatusState({
    this.pcName = 'Dell OptiPlex 3080',
    this.online = false,
    this.configured = false,
    this.cpuPercent,
    this.ramPercent,
    this.ramUsedGb,
    this.ramTotalGb,
    this.diskPercent,
    this.diskFreeGb,
    this.uptimeSeconds,
    this.temperatures = const {},
    this.runningApps = const [],
    this.dashboardWidgets = const [],
    this.serversData,
    this.statusMessage,
  });

  final String pcName;
  final bool online;
  final bool configured;
  final double? cpuPercent;
  final double? ramPercent;
  final double? ramUsedGb;
  final double? ramTotalGb;
  final double? diskPercent;
  final double? diskFreeGb;
  final int? uptimeSeconds;
  final Map<String, dynamic> temperatures;
  final List<RunningAppInfo> runningApps;
  final List<String> dashboardWidgets;
  final Map<String, dynamic>? serversData;
  final String? statusMessage;
}

final pcControlProvider =
    AsyncNotifierProvider<PcControlNotifier, PcStatusState>(
  PcControlNotifier.new,
);

/// Manages Wake-on-LAN, Windows 11 PC Agent telemetry/power, and Server Monitoring.
class PcControlNotifier extends AsyncNotifier<PcStatusState> {
  @override
  Future<PcStatusState> build() async => _fetchAll();

  Future<void> refresh({bool silent = false}) async {
    if (!silent) {
      state = const AsyncLoading();
    }
    try {
      final next = await _fetchAll();
      // During silent real-time polling, avoid flickering to offline on 1 transient error.
      if (silent &&
          !next.online &&
          (state.value?.online ?? false) &&
          (next.statusMessage?.contains('unreachable') ?? false)) {
        return;
      }
      state = AsyncData(next);
    } catch (e, st) {
      if (!silent) {
        state = AsyncError(e, st);
      }
    }
  }

  Future<PcStatusState> _fetchAll() async {
    final settings = await ref.read(settingsProvider.future);
    final secure = ref.read(secureStorageProvider);
    final pcIp = settings.pcIp.trim();
    final pcMac = settings.pcMac.trim();
    final backendUrl =
        settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');

    if (settings.offlineModeForced) {
      return PcStatusState(
        pcName: settings.pcName,
        configured: pcIp.isNotEmpty || pcMac.isNotEmpty,
        statusMessage: 'Offline Mode aktif.',
      );
    }

    if (pcIp.isEmpty && pcMac.isEmpty && backendUrl.isEmpty) {
      return PcStatusState(pcName: settings.pcName, configured: false);
    }

    Map<String, dynamic>? pcData;
    Map<String, dynamic>? serversData;
    String? msg;

    if (pcIp.isNotEmpty) {
      final pcToken =
          (await secure.read(AppConstants.securePcAgentToken)) ?? '';
      try {
        final r = await http.get(
          Uri.parse('http://$pcIp:8765/metrics'),
          headers: {
            if (pcToken.isNotEmpty) 'Authorization': 'Bearer $pcToken',
          },
        ).timeout(const Duration(seconds: 2));
        if (r.statusCode == 200) {
          pcData = jsonDecode(r.body) as Map<String, dynamic>;
          pcData['online'] = true;
        }
      } catch (e) {
        msg = 'LAN unreachable ($e)';
      }
    }

    // Fall back to DIAN Backend / Supabase Relay when direct LAN is blocked or away.
    if (pcData == null && backendUrl.isNotEmpty) {
      final token = (await secure.read(AppConstants.secureBackendToken)) ?? '';
      final headers = {
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      try {
        final r = await http
            .get(
              Uri.parse(AppConstants.backendEndpoint(backendUrl, '/pc/status')),
              headers: headers,
            )
            .timeout(const Duration(seconds: 5));
        if (r.statusCode == 200) {
          pcData = jsonDecode(r.body) as Map<String, dynamic>;
          msg = pcData['detail'] as String?;
        } else {
          msg = 'Backend PC status HTTP ${r.statusCode}';
        }
      } catch (e) {
        msg = 'PC Offline / Relay unreachable ($e)';
      }

      if (!AppConstants.isSupabaseUrl(backendUrl)) {
        try {
          final sr = await http
              .get(Uri.parse('$backendUrl/api/v1/servers'), headers: headers)
              .timeout(const Duration(seconds: 6));
          if (sr.statusCode == 200) {
            serversData = jsonDecode(sr.body) as Map<String, dynamic>;
          }
        } catch (_) {}
      }
    }

    return PcStatusState(
      pcName: settings.pcName,
      configured: true,
      online: (pcData?['online'] as bool?) ?? false,
      cpuPercent: (pcData?['cpu_percent'] as num?)?.toDouble(),
      ramPercent: (pcData?['ram_percent'] as num?)?.toDouble(),
      ramUsedGb: (pcData?['ram_used_gb'] as num?)?.toDouble(),
      ramTotalGb: (pcData?['ram_total_gb'] as num?)?.toDouble(),
      diskPercent: (pcData?['disk_percent'] as num?)?.toDouble(),
      diskFreeGb: (pcData?['disk_free_gb'] as num?)?.toDouble(),
      uptimeSeconds: pcData?['uptime_seconds'] as int?,
      temperatures:
          (pcData?['temperatures'] as Map<String, dynamic>?) ?? const {},
      runningApps: ((pcData?['running_apps'] as List?) ?? const [])
          .map(RunningAppInfo.fromJson)
          .where((a) => a.name.isNotEmpty)
          .toList(),
      dashboardWidgets: ((pcData?['dashboard_widgets'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      serversData: serversData,
      statusMessage: msg ?? (pcData?['detail'] as String?),
    );
  }

  /// Sends Magic Packet and then verifies network status (never assumes PC is ON).
  Future<String> sendWakeOnLan() async {
    final settings = await ref.read(settingsProvider.future);
    final mac = settings.pcMac.trim();
    if (mac.isEmpty) {
      throw StateError('PC MAC Address belum dikonfigurasi di Settings.');
    }

    final db = ref.read(localDatabaseProvider);
    final secure = ref.read(secureStorageProvider);
    final backendUrl =
        settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');

    if (backendUrl.isNotEmpty && !AppConstants.isSupabaseUrl(backendUrl)) {
      try {
        final token = (await secure.read(AppConstants.secureBackendToken)) ?? '';
        final resp = await http
            .post(
              Uri.parse('$backendUrl/api/v1/pc/wol'),
              headers: {if (token.isNotEmpty) 'Authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 4));
        if (resp.statusCode < 400) {
          final body = jsonDecode(resp.body) as Map<String, dynamic>;
          final verified = (body['verified_online'] as bool?) ?? false;
          await db.addActivityLog(
            source: 'PC Control',
            action: 'Sent WoL Magic Packet',
            status: verified ? 'VERIFIED ON' : 'SENT (UNVERIFIED)',
            detail: mac,
          );
          await refresh();
          return verified
              ? 'Magic Packet terkirim dan PC terverifikasi ONLINE.'
              : 'Magic Packet terkirim ke $mac. Menunggu verifikasi PC online di jaringan.';
        }
      } catch (_) {
        // Backend may live on the target PC itself; fall back to direct LAN UDP WoL.
      }
    }

    // Local LAN UDP Magic Packet fallback
    final cleanMac = mac.replaceAll(RegExp(r'[:-]'), '');
    if (cleanMac.length != 12) {
      throw FormatException('Format MAC Address tidak valid: $mac');
    }
    final macBytes = [
      for (var i = 0; i < 12; i += 2)
        int.parse(cleanMac.substring(i, i + 2), radix: 16),
    ];
    final packet = <int>[
      ...List.filled(6, 0xFF),
      for (var i = 0; i < 16; i++) ...macBytes,
    ];
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    socket.send(packet, InternetAddress('255.255.255.255'), 9);
    socket.close();

    await db.addActivityLog(
      source: 'PC Control',
      action: 'Sent LAN WoL Magic Packet',
      status: 'SENT',
      detail: mac,
    );
    await refresh();
    return 'Magic Packet LAN terkirim ke $mac. Refresh untuk verifikasi status PC.';
  }

  Future<void> sendPowerAction(String action) async {
    final settings = await ref.read(settingsProvider.future);
    final secure = ref.read(secureStorageProvider);
    final db = ref.read(localDatabaseProvider);
    final backendUrl =
        settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');

    var sentViaLan = false;
    if (settings.pcIp.trim().isNotEmpty) {
      final pcToken =
          (await secure.read(AppConstants.securePcAgentToken)) ?? '';
      try {
        final resp = await http
            .post(
              Uri.parse('http://${settings.pcIp.trim()}:8765/power'),
              headers: {
                'Content-Type': 'application/json',
                if (pcToken.isNotEmpty) 'Authorization': 'Bearer $pcToken',
              },
              body: jsonEncode({'action': action, 'confirmed': true}),
            )
            .timeout(const Duration(seconds: 2));
        if (resp.statusCode < 400) {
          sentViaLan = true;
        }
      } catch (_) {}
    }

    if (!sentViaLan) {
      if (backendUrl.isEmpty) {
        throw StateError('PC LAN tidak terjangkau & Backend belum diset.');
      }
      final token = (await secure.read(AppConstants.secureBackendToken)) ?? '';
      final resp = await http
          .post(
            Uri.parse(AppConstants.backendEndpoint(backendUrl, '/pc/power')),
            headers: {
              'Content-Type': 'application/json',
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'action': action,
              'confirmed': true,
              'pc_name': settings.pcName,
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode >= 400) {
        throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
      }
    }

    await db.addActivityLog(
      source: 'PC Control',
      action: 'Power action: $action',
      status: 'CONFIRMED',
      detail: settings.pcName,
    );
    await refresh();
  }

  /// Fetch latest PC screen JPEG frame (direct LAN first, then Cloud Relay).
  Future<ScreenFrameResult> fetchScreenFrame({
    int maxWidth = 1024,
    int quality = 55,
  }) async {
    final settings = await ref.read(settingsProvider.future);
    final secure = ref.read(secureStorageProvider);
    final pcIp = settings.pcIp.trim();
    final backendUrl =
        settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');

    if (pcIp.isNotEmpty) {
      final pcToken =
          (await secure.read(AppConstants.securePcAgentToken)) ?? '';
      try {
        final r = await http
            .get(
              Uri.parse(
                  'http://$pcIp:8765/screen?max_width=$maxWidth&quality=$quality'),
              headers: {
                if (pcToken.isNotEmpty) 'Authorization': 'Bearer $pcToken',
              },
            )
            .timeout(const Duration(milliseconds: 1800));
        if (r.statusCode == 200) {
          final data = jsonDecode(r.body) as Map<String, dynamic>;
          final b64 = (data['screen_base64'] ?? '').toString();
          if (b64.isNotEmpty) {
            return ScreenFrameResult(
              bytes: base64Decode(b64),
              online: true,
              viaLan: true,
            );
          }
        }
      } catch (_) {}
    }

    if (backendUrl.isEmpty) {
      return const ScreenFrameResult(online: false, viaLan: false);
    }

    final token = (await secure.read(AppConstants.secureBackendToken)) ?? '';
    final uri = Uri.parse(AppConstants.backendEndpoint(backendUrl, '/pc/screen'))
        .replace(queryParameters: {'pc_name': settings.pcName});
    final r = await http.get(
      uri,
      headers: {
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 6));

    if (r.statusCode != 200) {
      throw Exception('HTTP ${r.statusCode}');
    }
    final data = jsonDecode(r.body) as Map<String, dynamic>;
    final b64 = (data['screen_base64'] ?? '').toString();
    return ScreenFrameResult(
      bytes: b64.isNotEmpty ? base64Decode(b64) : null,
      online: (data['online'] as bool?) ?? false,
      viaLan: false,
    );
  }

  /// Send mouse/keyboard input to PC (direct LAN first, then Cloud Relay).
  Future<bool> sendRemoteInput(
    String action, {
    Map<String, dynamic> payload = const {},
  }) async {
    final settings = await ref.read(settingsProvider.future);
    final secure = ref.read(secureStorageProvider);
    final pcIp = settings.pcIp.trim();
    final backendUrl =
        settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');

    if (pcIp.isNotEmpty) {
      final pcToken =
          (await secure.read(AppConstants.securePcAgentToken)) ?? '';
      try {
        final r = await http
            .post(
              Uri.parse('http://$pcIp:8765/input'),
              headers: {
                'Content-Type': 'application/json',
                if (pcToken.isNotEmpty) 'Authorization': 'Bearer $pcToken',
              },
              body: jsonEncode({'action': action, 'payload': payload}),
            )
            .timeout(const Duration(milliseconds: 1500));
        if (r.statusCode < 400) return true;
      } catch (_) {}
    }

    if (backendUrl.isEmpty) return false;
    final token = (await secure.read(AppConstants.secureBackendToken)) ?? '';
    final r = await http
        .post(
          Uri.parse(AppConstants.backendEndpoint(backendUrl, '/pc/input')),
          headers: {
            'Content-Type': 'application/json',
            if (token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'pc_name': settings.pcName,
            'action': action,
            'payload': payload,
          }),
        )
        .timeout(const Duration(seconds: 5));
    return r.statusCode < 400;
  }
}

class ScreenFrameResult {
  const ScreenFrameResult({
    this.bytes,
    required this.online,
    required this.viaLan,
  });

  final Uint8List? bytes;
  final bool online;
  final bool viaLan;
}
