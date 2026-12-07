/// Non-sensitive configuration persisted in SQLite, plus credential presence flags.
class JarvisSettings {
  const JarvisSettings({
    this.backendUrl = '',
    this.homeAssistantUrl = '',
    this.pcName = 'Dell OptiPlex 3080',
    this.pcIp = '',
    this.pcMac = '',
    this.lowRamMode = true,
    this.reduceAnimations = false,
    this.offlineModeForced = false,
    this.voiceLocale = 'id-ID',
    this.voiceName = '',
    this.voiceRate = 0.52,
    this.voicePitch = 0.98,
    this.voiceVolume = 1.0,
    this.wakeWordEnabled = false,
    this.alwaysListen = true,
    this.weatherCity = 'Bandung',
    this.hasBackendToken = false,
    this.hasHomeAssistantToken = false,
    this.hasPcAgentToken = false,
  });

  final String backendUrl;
  final String homeAssistantUrl;
  final String pcName;
  final String pcIp;
  final String pcMac;
  final bool lowRamMode;
  final bool reduceAnimations;
  final bool offlineModeForced;
  final String voiceLocale;
  final String voiceName;
  final double voiceRate;
  final double voicePitch;
  final double voiceVolume;
  final bool wakeWordEnabled;
  final bool alwaysListen;
  final String weatherCity;

  final bool hasBackendToken;
  final bool hasHomeAssistantToken;
  final bool hasPcAgentToken;

  JarvisSettings copyWith({
    String? backendUrl,
    String? homeAssistantUrl,
    String? pcName,
    String? pcIp,
    String? pcMac,
    bool? lowRamMode,
    bool? reduceAnimations,
    bool? offlineModeForced,
    String? voiceLocale,
    String? voiceName,
    double? voiceRate,
    double? voicePitch,
    double? voiceVolume,
    bool? wakeWordEnabled,
    bool? alwaysListen,
    String? weatherCity,
    bool? hasBackendToken,
    bool? hasHomeAssistantToken,
    bool? hasPcAgentToken,
  }) {
    return JarvisSettings(
      backendUrl: backendUrl ?? this.backendUrl,
      homeAssistantUrl: homeAssistantUrl ?? this.homeAssistantUrl,
      pcName: pcName ?? this.pcName,
      pcIp: pcIp ?? this.pcIp,
      pcMac: pcMac ?? this.pcMac,
      lowRamMode: lowRamMode ?? this.lowRamMode,
      reduceAnimations: reduceAnimations ?? this.reduceAnimations,
      offlineModeForced: offlineModeForced ?? this.offlineModeForced,
      voiceLocale: voiceLocale ?? this.voiceLocale,
      voiceName: voiceName ?? this.voiceName,
      voiceRate: voiceRate ?? this.voiceRate,
      voicePitch: voicePitch ?? this.voicePitch,
      voiceVolume: voiceVolume ?? this.voiceVolume,
      wakeWordEnabled: wakeWordEnabled ?? this.wakeWordEnabled,
      alwaysListen: alwaysListen ?? this.alwaysListen,
      weatherCity: weatherCity ?? this.weatherCity,
      hasBackendToken: hasBackendToken ?? this.hasBackendToken,
      hasHomeAssistantToken:
          hasHomeAssistantToken ?? this.hasHomeAssistantToken,
      hasPcAgentToken: hasPcAgentToken ?? this.hasPcAgentToken,
    );
  }
}
