import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/local_database.dart';
import '../../core/network/connectivity_service.dart';
import '../settings/settings_model.dart';
import '../settings/settings_provider.dart';

class SystemDashboardState {
  const SystemDashboardState({
    required this.networkLabel,
    required this.isNetworkOnline,
    required this.aiBackendHealth,
    required this.homeAssistantHealth,
    required this.pcHealth,
    required this.recentLogs,
    this.lastCheckedAt,
  });

  final String networkLabel;
  final bool isNetworkOnline;
  final ConnectionHealth aiBackendHealth;
  final ConnectionHealth homeAssistantHealth;
  final ConnectionHealth pcHealth;
  final List<ActivityLogEntry> recentLogs;
  final DateTime? lastCheckedAt;
}

final homeStatusProvider =
    AsyncNotifierProvider<HomeStatusNotifier, SystemDashboardState>(
  HomeStatusNotifier.new,
);

/// Evaluates real network status, configured endpoint health, and local logs.
class HomeStatusNotifier extends AsyncNotifier<SystemDashboardState> {
  @override
  Future<SystemDashboardState> build() async {
    final settings = await ref.watch(settingsProvider.future);
    return _evaluate(settings);
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final settings = await ref.read(settingsProvider.future);
      final result = await _evaluate(settings);
      final db = ref.read(localDatabaseProvider);
      await db.addActivityLog(
        source: 'System',
        action: 'Refreshed dashboard status',
        status: result.isNetworkOnline ? 'ONLINE' : 'OFFLINE',
        detail: 'Network: ${result.networkLabel}',
      );
      final updatedLogs = await db.getRecentActivityLogs(limit: 8);
      return SystemDashboardState(
        networkLabel: result.networkLabel,
        isNetworkOnline: result.isNetworkOnline,
        aiBackendHealth: result.aiBackendHealth,
        homeAssistantHealth: result.homeAssistantHealth,
        pcHealth: result.pcHealth,
        recentLogs: updatedLogs,
        lastCheckedAt: result.lastCheckedAt,
      );
    });
  }

  Future<SystemDashboardState> _evaluate(JarvisSettings settings) async {
    final checker = ref.read(healthCheckerProvider);
    final db = ref.read(localDatabaseProvider);

    final hasNet = settings.offlineModeForced
        ? false
        : await checker.hasNetworkConnection();
    final netLabel = settings.offlineModeForced
        ? 'Offline (Forced)'
        : await checker.describeNetwork();

    ConnectionHealth aiHealth;
    ConnectionHealth haHealth;
    ConnectionHealth pcHealth;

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
      aiHealth = await checker.probeEndpoint(
        settings.backendUrl,
        healthPath: '/api/v1/health',
      );
      haHealth = await checker.probeEndpoint(
        settings.homeAssistantUrl,
        healthPath: '/api/',
      );
      // PC Agent is Phase 6; reflect configured/unconfigured honestly.
      pcHealth = settings.pcIp.isEmpty
          ? ConnectionHealth.unconfigured
          : ConnectionHealth.offline;
    }

    final logs = await db.getRecentActivityLogs(limit: 8);

    return SystemDashboardState(
      networkLabel: netLabel,
      isNetworkOnline: hasNet,
      aiBackendHealth: aiHealth,
      homeAssistantHealth: haHealth,
      pcHealth: pcHealth,
      recentLogs: logs,
      lastCheckedAt: DateTime.now(),
    );
  }
}
