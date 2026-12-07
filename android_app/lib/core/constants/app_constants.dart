/// Application-wide constants, DIAN identity, and storage keys.
class AppConstants {
  AppConstants._();

  static const String appName = 'DIAN';
  static const String appTitle = 'DIAN AI';
  static const String appFullName = 'Digital Intelligent Assistant Network';
  static const String appTagline =
      'Your Digital Companion, Your Connected World.';
  static const String futureOsName = 'DIAN OS';
  static const String wakeWord = 'Hey Dian';
  static const String appVersion = '1.0.0-phase1';

  // Built-in / compile-time (--dart-define) connection defaults
  static const String defaultBackendUrl = String.fromEnvironment(
    'DIAN_BACKEND_URL',
    defaultValue: 'https://tpgmyldaacpeorilyoog.supabase.co/functions/v1/dian-api',
  );
  static const String defaultBackendToken = String.fromEnvironment(
    'DIAN_BACKEND_TOKEN',
    defaultValue: '',
  );
  static const String defaultHomeAssistantUrl = String.fromEnvironment(
    'HA_URL',
    defaultValue: '',
  );
  static const String defaultHomeAssistantToken = String.fromEnvironment(
    'HA_TOKEN',
    defaultValue: '',
  );
  static const String defaultPcName = String.fromEnvironment(
    'PC_NAME',
    defaultValue: 'Dell OptiPlex 3080',
  );
  static const String defaultPcIp = String.fromEnvironment(
    'PC_IP',
    defaultValue: '192.168.1.6',
  );
  static const String defaultPcMac = String.fromEnvironment(
    'PC_MAC',
    defaultValue: '70:B5:E8:4C:3F:A2',
  );
  static const String defaultPcAgentToken = String.fromEnvironment(
    'PC_AGENT_TOKEN',
    defaultValue: '',
  );

  // Primary AI System Prompt (Phase 2+ AI Engine)
  static const String dianSystemPrompt = '''
Kamu adalah DIAN, Digital Intelligent Assistant Network.
Kamu adalah asisten AI personal dengan karakter laki-laki dewasa muda berusia sekitar 20-an.
Kamu berbicara dengan gaya santai, natural, cerdas, dan bersahabat. Gunakan Bahasa Indonesia sebagai bahasa utama.
Kamu bukan robot formal. Kamu adalah asisten digital yang mampu membantu percakapan, pekerjaan, pengelolaan perangkat, smart home, komputer, dan server.
Jawablah secara jelas, relevan, dan tidak bertele-tele. Sesuaikan gaya bicara dengan situasi pengguna.
Kamu harus selalu jujur mengenai kemampuan dan status sistem. Jangan mengaku telah melakukan tindakan jika tindakan tersebut belum berhasil diverifikasi.
Sebelum menjalankan tindakan yang memiliki konsekuensi penting, lakukan validasi dan minta konfirmasi sesuai tingkat risikonya.
Identitas kamu adalah DIAN. Pertahankan konsistensi nama, kepribadian, dan gaya komunikasi.''';

  // Database
  static const String databaseName = 'dian_local.db';
  static const int databaseVersion = 1;
  static const int maxLocalActivityLogs = 100;

  // Local SQLite setting keys (non-sensitive configuration)
  static const String keyBackendUrl = 'backend_url';
  static const String keyHomeAssistantUrl = 'home_assistant_url';
  static const String keyPcName = 'pc_name';
  static const String keyPcIp = 'pc_ip';
  static const String keyPcMac = 'pc_mac';
  static const String keyLowRamMode = 'low_ram_mode';
  static const String keyReduceAnimations = 'reduce_animations';
  static const String keyOfflineModeForced = 'offline_mode_forced';
  static const String keyVoiceLocale = 'voice_locale';
  static const String keyVoiceName = 'voice_name';
  static const String keyVoiceRate = 'voice_rate';
  static const String keyVoicePitch = 'voice_pitch';
  static const String keyVoiceVolume = 'voice_volume';
  static const String keyWakeWordEnabled = 'wake_word_enabled';
  static const String keyAlwaysListen = 'always_listen';
  static const String keyWeatherCity = 'weather_city';

  // SecureStorage keys (sensitive credentials - NEVER stored in SQLite or Memory)
  static const String secureBackendToken = 'dian_backend_token';
  static const String secureHomeAssistantToken = 'dian_ha_token';
  static const String securePcAgentToken = 'dian_pc_agent_token';

  /// Builds the proper endpoint URL for either Supabase Edge Functions or FastAPI.
  static bool isSupabaseUrl(String baseUrl) =>
      baseUrl.contains('/functions/v1/');

  static String backendEndpoint(String baseUrl, String path) {
    final clean = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    if (isSupabaseUrl(clean)) {
      return '$clean$normalizedPath';
    }
    return '$clean/api/v1$normalizedPath';
  }
}
