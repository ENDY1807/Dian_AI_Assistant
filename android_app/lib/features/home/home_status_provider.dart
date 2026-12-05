import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import '../../core/database/local_database.dart';
import '../../core/network/connectivity_service.dart';
import '../settings/settings_model.dart';
import '../settings/settings_provider.dart';

class WeatherInfo {
  const WeatherInfo({
    required this.city,
    required this.temperatureC,
    required this.condition,
    required this.humidity,
    required this.windKmh,
  });

  final String city;
  final double temperatureC;
  final String condition;
  final int humidity;
  final double windKmh;
}

class AiUsageInfo {
  const AiUsageInfo({
    required this.provider,
    required this.model,
    required this.requestsToday,
    required this.requestsLastMinute,
    required this.lastStatus,
    this.dailyResetInSeconds,
    this.minuteResetInSeconds = 0,
  });

  final String provider;
  final String model;
  final int requestsToday;
  final int requestsLastMinute;
  final String lastStatus;
  final int? dailyResetInSeconds;
  final int minuteResetInSeconds;
}

class PcNotificationItem {
  const PcNotificationItem({
    required this.id,
    required this.level,
    required this.title,
    required this.message,
  });

  final String id;
  final String level;
  final String title;
  final String message;
}

class PcPermissionRequest {
  const PcPermissionRequest({
    required this.id,
    required this.pcName,
    required this.action,
    required this.reason,
  });

  final String id;
  final String pcName;
  final String action;
  final String reason;
}

class SystemDashboardState {
  const SystemDashboardState({
    required this.networkLabel,
    required this.isNetworkOnline,
    required this.aiBackendHealth,
    required this.homeAssistantHealth,
    required this.pcHealth,
    required this.recentLogs,
    this.weather,
    this.aiUsage,
    this.pcNotifications = const [],
    this.pendingPermissions = const [],
    this.lastCheckedAt,
  });

  final String networkLabel;
  final bool isNetworkOnline;
  final ConnectionHealth aiBackendHealth;
  final ConnectionHealth homeAssistantHealth;
  final ConnectionHealth pcHealth;
  final List<ActivityLogEntry> recentLogs;
  final WeatherInfo? weather;
  final AiUsageInfo? aiUsage;
  final List<PcNotificationItem> pcNotifications;
  final List<PcPermissionRequest> pendingPermissions;
  final DateTime? lastCheckedAt;
}

final homeStatusProvider =
    AsyncNotifierProvider<HomeStatusNotifier, SystemDashboardState>(
  HomeStatusNotifier.new,
);

/// Evaluates real network status, weather, AI usage, PC alerts, and local logs.
class HomeStatusNotifier extends AsyncNotifier<SystemDashboardState> {
  @override
  Future<SystemDashboardState> build() async {
    final settings = await ref.watch(settingsProvider.future);
    return _evaluate(settings);
  }

  Future<void> refresh({bool silent = false}) async {
    if (!silent) {
      state = const AsyncLoading();
    }
    try {
      final settings = await ref.read(settingsProvider.future);
      final result = await _evaluate(settings);
      final db = ref.read(localDatabaseProvider);
      if (!silent) {
        await db.addActivityLog(
          source: 'System',
          action: 'Refreshed dashboard status',
          status: result.isNetworkOnline ? 'ONLINE' : 'OFFLINE',
          detail: 'Network: ${result.networkLabel}',
        );
      }
      final updatedLogs = await db.getRecentActivityLogs(limit: 8);
      state = AsyncData(
        SystemDashboardState(
          networkLabel: result.networkLabel,
          isNetworkOnline: result.isNetworkOnline,
          aiBackendHealth: result.aiBackendHealth,
          homeAssistantHealth: result.homeAssistantHealth,
          pcHealth: result.pcHealth,
          recentLogs: updatedLogs,
          weather: result.weather,
          aiUsage: result.aiUsage,
          pcNotifications: result.pcNotifications,
          pendingPermissions: result.pendingPermissions,
          lastCheckedAt: result.lastCheckedAt,
        ),
      );
    } catch (e, st) {
      if (!silent) {
        state = AsyncError(e, st);
      }
    }
  }

  Future<void> respondPermission(String id, bool approved) async {
    final settings = await ref.read(settingsProvider.future);
    final token = (await ref
            .read(secureStorageProvider)
            .read(AppConstants.secureBackendToken)) ??
        '';
    final backendUrl =
        settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (backendUrl.isNotEmpty && token.isNotEmpty) {
      await http
          .post(
            Uri.parse(AppConstants.backendEndpoint(
                backendUrl, '/pc/permissions/respond')),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'id': id, 'approved': approved}),
          )
          .timeout(const Duration(seconds: 5));
    }
    await ref.read(localDatabaseProvider).addActivityLog(
          source: 'Permission',
          action: approved ? 'Approved PC action' : 'Rejected PC action',
          status: approved ? 'ALLOWED' : 'DENIED',
          detail: id,
        );
    await refresh();
  }

  Future<SystemDashboardState> _evaluate(JarvisSettings settings) async {
    final checker = ref.read(healthCheckerProvider);
    final db = ref.read(localDatabaseProvider);
    final secure = ref.read(secureStorageProvider);

    final hasNet = settings.offlineModeForced
        ? false
        : await checker.hasNetworkConnection();
    final netLabel = settings.offlineModeForced
        ? 'Offline (Forced)'
        : await checker.describeNetwork();

    ConnectionHealth aiHealth;
    ConnectionHealth haHealth;
    ConnectionHealth pcHealth;
    WeatherInfo? weather;
    AiUsageInfo? aiUsage;
    List<PcNotificationItem> pcNotifications = const [];
    List<PcPermissionRequest> pendingPermissions = const [];

    if (!hasNet) {
      aiHealth = settings.backendUrl.isEmpty
          ? ConnectionHealth.unconfigured
          : ConnectionHealth.offline;
      haHealth = settings.homeAssistantUrl.isEmpty
          ? ConnectionHealth.unconfigured
          : ConnectionHealth.offline;
      pcHealth = settings.pcIp.isEmpty
          ? ConnectionHealth.unconfigured
          : ConnectionHealth.offline;
    } else {
      final healthSuffix = AppConstants.isSupabaseUrl(settings.backendUrl)
          ? '/health'
          : '/api/v1/health';
      aiHealth = await checker.probeEndpoint(
        settings.backendUrl,
        healthPath: healthSuffix,
      );
      haHealth = await checker.probeEndpoint(
        settings.homeAssistantUrl,
        healthPath: '/api/',
      );

      final backendUrl =
          settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final backendToken =
          (await secure.read(AppConstants.secureBackendToken)) ?? '';

      if (backendUrl.isNotEmpty && aiHealth == ConnectionHealth.online) {
        aiUsage = await _fetchAiUsage(backendUrl);
        pcNotifications = await _fetchPcNotifications(
          backendUrl: backendUrl,
          backendToken: backendToken,
          pcIp: settings.pcIp.trim(),
          pcToken: (await secure.read(AppConstants.securePcAgentToken)) ?? '',
        );
        pendingPermissions = await _fetchPendingPermissions(
          backendUrl: backendUrl,
          backendToken: backendToken,
          pcName: settings.pcName,
        );
        pcHealth = pcNotifications.any((n) => n.id == 'pc-offline')
            ? ConnectionHealth.offline
            : (settings.pcIp.isEmpty && pcNotifications.isEmpty
                ? ConnectionHealth.unconfigured
                : ConnectionHealth.online);
      } else {
        pcHealth = settings.pcIp.isEmpty
            ? ConnectionHealth.unconfigured
            : ConnectionHealth.offline;
      }

      weather = await _fetchWeather(settings.weatherCity);
    }

    final logs = await db.getRecentActivityLogs(limit: 8);

    return SystemDashboardState(
      networkLabel: netLabel,
      isNetworkOnline: hasNet,
      aiBackendHealth: aiHealth,
      homeAssistantHealth: haHealth,
      pcHealth: pcHealth,
      recentLogs: logs,
      weather: weather,
      aiUsage: aiUsage,
      pcNotifications: pcNotifications,
      pendingPermissions: pendingPermissions,
      lastCheckedAt: DateTime.now(),
    );
  }

  Future<List<PcPermissionRequest>> _fetchPendingPermissions({
    required String backendUrl,
    required String backendToken,
    required String pcName,
  }) async {
    if (backendToken.isEmpty || !AppConstants.isSupabaseUrl(backendUrl)) {
      return const [];
    }
    try {
      final resp = await http
          .get(
            Uri.parse(
              '${AppConstants.backendEndpoint(backendUrl, '/pc/permissions')}?pc_name=${Uri.encodeComponent(pcName)}',
            ),
            headers: {'Authorization': 'Bearer $backendToken'},
          )
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return const [];
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list.cast<Map<String, dynamic>>().map((m) {
        return PcPermissionRequest(
          id: (m['id'] ?? '').toString(),
          pcName: (m['pc_name'] ?? pcName).toString(),
          action: (m['action'] ?? '').toString(),
          reason: (m['reason'] ?? '').toString(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<AiUsageInfo?> _fetchAiUsage(String backendUrl) async {
    try {
      final resp = await http
          .get(Uri.parse(AppConstants.backendEndpoint(backendUrl, '/health')))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final usage = data['ai_usage'] as Map<String, dynamic>?;
      if (usage == null) return null;
      return AiUsageInfo(
        provider: (usage['provider'] ?? '').toString(),
        model: (usage['model'] ?? '').toString(),
        requestsToday: (usage['requests_today'] as num?)?.toInt() ?? 0,
        requestsLastMinute:
            (usage['requests_last_minute'] as num?)?.toInt() ?? 0,
        lastStatus: (usage['last_status'] ?? 'IDLE').toString(),
        dailyResetInSeconds:
            (usage['daily_reset_in_seconds'] as num?)?.toInt(),
        minuteResetInSeconds:
            (usage['minute_reset_in_seconds'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<PcNotificationItem>> _fetchPcNotifications({
    required String backendUrl,
    required String backendToken,
    required String pcIp,
    required String pcToken,
  }) async {
    try {
      if (pcIp.isNotEmpty) {
        try {
          final resp = await http.get(
            Uri.parse('http://$pcIp:8765/notifications'),
            headers: {if (pcToken.isNotEmpty) 'Authorization': 'Bearer $pcToken'},
          ).timeout(const Duration(seconds: 2));
          if (resp.statusCode == 200) {
            final list = jsonDecode(resp.body) as List<dynamic>;
            return list.cast<Map<String, dynamic>>().map((m) {
              return PcNotificationItem(
                id: (m['id'] ?? '').toString(),
                level: (m['level'] ?? 'info').toString(),
                title: (m['title'] ?? '').toString(),
                message: (m['message'] ?? '').toString(),
              );
            }).toList();
          }
        } catch (_) {}
      }
      if (backendUrl.isNotEmpty && backendToken.isNotEmpty) {
        final resp = await http.get(
          Uri.parse(
              AppConstants.backendEndpoint(backendUrl, '/pc/notifications')),
          headers: {'Authorization': 'Bearer $backendToken'},
        ).timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200) {
          final list = jsonDecode(resp.body) as List<dynamic>;
          return list.cast<Map<String, dynamic>>().map((m) {
            return PcNotificationItem(
              id: (m['id'] ?? '').toString(),
              level: (m['level'] ?? 'info').toString(),
              title: (m['title'] ?? '').toString(),
              message: (m['message'] ?? '').toString(),
            );
          }).toList();
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<WeatherInfo?> _fetchWeather(String city) async {
    final configured = city.trim();
    try {
      double lat = -6.9175;
      double lon = 107.6191;
      var resolvedName = 'Bandung';

      // Auto-detect phone/device current city via GeoIP; fall back to Bandung.
      var resolvedFromGeo = false;
      if (configured.isEmpty ||
          configured.toLowerCase() == 'auto' ||
          configured.toLowerCase() == 'bandung') {
        try {
          final ipGeo = await http
              .get(Uri.parse('https://get.geojs.io/v1/ip/geo.json'))
              .timeout(const Duration(seconds: 3));
          if (ipGeo.statusCode == 200) {
            final g = jsonDecode(ipGeo.body) as Map<String, dynamic>;
            final parsedLat = double.tryParse((g['latitude'] ?? '').toString());
            final parsedLon =
                double.tryParse((g['longitude'] ?? '').toString());
            final detectedCity = (g['city'] ?? '').toString().trim();
            if (parsedLat != null &&
                parsedLon != null &&
                detectedCity.isNotEmpty) {
              lat = parsedLat;
              lon = parsedLon;
              resolvedName = detectedCity;
              resolvedFromGeo = true;
            }
          }
        } catch (_) {}
      }

      if (!resolvedFromGeo &&
          configured.isNotEmpty &&
          configured.toLowerCase() != 'auto') {
        final geoResp = await http
            .get(Uri.parse(
              'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(configured)}&count=1&language=id&format=json',
            ))
            .timeout(const Duration(seconds: 4));
        if (geoResp.statusCode == 200) {
          final geoData = jsonDecode(geoResp.body) as Map<String, dynamic>;
          final results = (geoData['results'] as List?) ?? [];
          if (results.isNotEmpty) {
            final place = results.first as Map<String, dynamic>;
            lat = (place['latitude'] as num).toDouble();
            lon = (place['longitude'] as num).toDouble();
            resolvedName = (place['name'] ?? configured).toString();
          }
        }
      }

      final wxResp = await http
          .get(Uri.parse(
            'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m',
          ))
          .timeout(const Duration(seconds: 4));
      if (wxResp.statusCode != 200) return null;
      final wxData = jsonDecode(wxResp.body) as Map<String, dynamic>;
      final cur = wxData['current'] as Map<String, dynamic>;
      return WeatherInfo(
        city: resolvedName,
        temperatureC: (cur['temperature_2m'] as num?)?.toDouble() ?? 0.0,
        condition: _describeWmoCode(
          (cur['weather_code'] as num?)?.toInt() ?? 0,
        ),
        humidity: (cur['relative_humidity_2m'] as num?)?.toInt() ?? 0,
        windKmh: (cur['wind_speed_10m'] as num?)?.toDouble() ?? 0.0,
      );
    } catch (_) {
      return null;
    }
  }

  static String _describeWmoCode(int code) {
    if (code == 0) return 'Cerah';
    if (code <= 3) return 'Berawan';
    if (code <= 48) return 'Berkabut';
    if (code <= 67) return 'Hujan';
    if (code <= 77) return 'Salju';
    if (code <= 82) return 'Hujan Deras';
    return 'Badai Petir';
  }
}
