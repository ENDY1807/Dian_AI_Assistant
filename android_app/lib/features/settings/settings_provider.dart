import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/local_database.dart';
import '../../core/network/connectivity_service.dart';
import '../../core/security/secure_storage_service.dart';
import 'settings_model.dart';

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  return LocalDatabase();
});

final secureStorageProvider = Provider<SecureKeyStore>((ref) {
  return SecureStorageService();
});

final healthCheckerProvider = Provider<SystemHealthChecker>((ref) {
  return SystemHealthChecker();
});

final settingsProvider =
    AsyncNotifierProvider<SettingsNotifier, JarvisSettings>(
  SettingsNotifier.new,
);

/// Manages persisted application settings and encrypted tokens.
class SettingsNotifier extends AsyncNotifier<JarvisSettings> {
  @override
  Future<JarvisSettings> build() async {
    return _loadSettings();
  }

  Future<JarvisSettings> _loadSettings() async {
    final db = ref.read(localDatabaseProvider);
    final secure = ref.read(secureStorageProvider);

    final map = await db.getAllSettings();
    final storedBackendToken =
        await secure.read(AppConstants.secureBackendToken);
    if ((storedBackendToken == null || storedBackendToken.isEmpty) &&
        AppConstants.defaultBackendToken.isNotEmpty) {
      await secure.write(
          AppConstants.secureBackendToken, AppConstants.defaultBackendToken);
    }
    final storedHaToken =
        await secure.read(AppConstants.secureHomeAssistantToken);
    if ((storedHaToken == null || storedHaToken.isEmpty) &&
        AppConstants.defaultHomeAssistantToken.isNotEmpty) {
      await secure.write(AppConstants.secureHomeAssistantToken,
          AppConstants.defaultHomeAssistantToken);
    }
    final storedPcToken =
        await secure.read(AppConstants.securePcAgentToken);
    if ((storedPcToken == null || storedPcToken.isEmpty) &&
        AppConstants.defaultPcAgentToken.isNotEmpty) {
      await secure.write(
          AppConstants.securePcAgentToken, AppConstants.defaultPcAgentToken);
    }

    final hasBackendToken =
        await secure.containsKey(AppConstants.secureBackendToken);
    final hasHaToken =
        await secure.containsKey(AppConstants.secureHomeAssistantToken);
    final hasPcToken =
        await secure.containsKey(AppConstants.securePcAgentToken);

    return JarvisSettings(
      backendUrl:
          map[AppConstants.keyBackendUrl] ?? AppConstants.defaultBackendUrl,
      homeAssistantUrl: map[AppConstants.keyHomeAssistantUrl] ??
          AppConstants.defaultHomeAssistantUrl,
      pcName: map[AppConstants.keyPcName] ?? AppConstants.defaultPcName,
      pcIp: map[AppConstants.keyPcIp] ?? AppConstants.defaultPcIp,
      pcMac: map[AppConstants.keyPcMac] ?? AppConstants.defaultPcMac,
      lowRamMode: (map[AppConstants.keyLowRamMode] ?? 'true') == 'true',
      reduceAnimations:
          (map[AppConstants.keyReduceAnimations] ?? 'false') == 'true',
      offlineModeForced:
          (map[AppConstants.keyOfflineModeForced] ?? 'false') == 'true',
      voiceLocale: map[AppConstants.keyVoiceLocale] ?? 'id-ID',
      voiceName: map[AppConstants.keyVoiceName] ?? '',
      voiceRate:
          double.tryParse(map[AppConstants.keyVoiceRate] ?? '') ?? 0.52,
      voicePitch:
          double.tryParse(map[AppConstants.keyVoicePitch] ?? '') ?? 0.98,
      voiceVolume:
          double.tryParse(map[AppConstants.keyVoiceVolume] ?? '') ?? 1.0,
      wakeWordEnabled:
          (map[AppConstants.keyWakeWordEnabled] ?? 'false') == 'true',
      alwaysListen:
          (map[AppConstants.keyAlwaysListen] ?? 'true') == 'true',
      weatherCity: map[AppConstants.keyWeatherCity] ?? 'Bandung',
      hasBackendToken: hasBackendToken,
      hasHomeAssistantToken: hasHaToken,
      hasPcAgentToken: hasPcToken,
    );
  }

  Future<void> saveConnectionSettings({
    required String backendUrl,
    required String homeAssistantUrl,
    required String pcName,
    required String pcIp,
    required String pcMac,
    String? backendToken,
    String? homeAssistantToken,
    String? pcAgentToken,
  }) async {
    final db = ref.read(localDatabaseProvider);
    final secure = ref.read(secureStorageProvider);

    await db.setSetting(AppConstants.keyBackendUrl, backendUrl.trim());
    await db.setSetting(
        AppConstants.keyHomeAssistantUrl, homeAssistantUrl.trim());
    await db.setSetting(
      AppConstants.keyPcName,
      pcName.trim().isEmpty ? 'Dell OptiPlex 3080' : pcName.trim(),
    );
    await db.setSetting(AppConstants.keyPcIp, pcIp.trim());
    await db.setSetting(AppConstants.keyPcMac, pcMac.trim().toUpperCase());

    if (backendToken != null && backendToken.trim().isNotEmpty) {
      await secure.write(
          AppConstants.secureBackendToken, backendToken.trim());
    }
    if (homeAssistantToken != null && homeAssistantToken.trim().isNotEmpty) {
      await secure.write(
          AppConstants.secureHomeAssistantToken, homeAssistantToken.trim());
    }
    if (pcAgentToken != null && pcAgentToken.trim().isNotEmpty) {
      await secure.write(
          AppConstants.securePcAgentToken, pcAgentToken.trim());
    }

    await db.addActivityLog(
      source: 'Settings',
      action: 'Updated connection configuration',
      status: 'SUCCESS',
      detail: backendUrl.trim().isEmpty ? 'Local-only mode' : backendUrl.trim(),
    );

    state = AsyncData(await _loadSettings());
  }

  Future<void> clearToken(String secureKey, String label) async {
    final db = ref.read(localDatabaseProvider);
    final secure = ref.read(secureStorageProvider);
    await secure.delete(secureKey);
    await db.addActivityLog(
      source: 'Security',
      action: 'Cleared $label token',
      status: 'SUCCESS',
    );
    state = AsyncData(await _loadSettings());
  }

  Future<void> updatePerformanceFlags({
    bool? lowRamMode,
    bool? reduceAnimations,
    bool? offlineModeForced,
  }) async {
    final db = ref.read(localDatabaseProvider);
    if (lowRamMode != null) {
      await db.setSetting(AppConstants.keyLowRamMode, lowRamMode.toString());
    }
    if (reduceAnimations != null) {
      await db.setSetting(
          AppConstants.keyReduceAnimations, reduceAnimations.toString());
    }
    if (offlineModeForced != null) {
      await db.setSetting(
          AppConstants.keyOfflineModeForced, offlineModeForced.toString());
    }
    await db.addActivityLog(
      source: 'Settings',
      action: 'Updated device optimization flags',
      status: 'SUCCESS',
    );
    state = AsyncData(await _loadSettings());
  }

  Future<void> clearActivityLogs() async {
    final db = ref.read(localDatabaseProvider);
    await db.clearActivityLogs();
  }

  Future<void> updateVoiceSettings({
    String? voiceLocale,
    String? voiceName,
    double? voiceRate,
    double? voicePitch,
    double? voiceVolume,
    bool? wakeWordEnabled,
    bool? alwaysListen,
    String? weatherCity,
  }) async {
    final db = ref.read(localDatabaseProvider);
    if (voiceLocale != null) {
      await db.setSetting(AppConstants.keyVoiceLocale, voiceLocale);
    }
    if (voiceName != null) {
      await db.setSetting(AppConstants.keyVoiceName, voiceName);
    }
    if (voiceRate != null) {
      await db.setSetting(AppConstants.keyVoiceRate, voiceRate.toStringAsFixed(2));
    }
    if (voicePitch != null) {
      await db.setSetting(AppConstants.keyVoicePitch, voicePitch.toStringAsFixed(2));
    }
    if (voiceVolume != null) {
      await db.setSetting(AppConstants.keyVoiceVolume, voiceVolume.toStringAsFixed(2));
    }
    if (wakeWordEnabled != null) {
      await db.setSetting(
          AppConstants.keyWakeWordEnabled, wakeWordEnabled.toString());
    }
    if (alwaysListen != null) {
      await db.setSetting(
          AppConstants.keyAlwaysListen, alwaysListen.toString());
    }
    if (weatherCity != null && weatherCity.trim().isNotEmpty) {
      await db.setSetting(AppConstants.keyWeatherCity, weatherCity.trim());
    }
    state = AsyncData(await _loadSettings());
  }
}
