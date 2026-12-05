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
      hasBackendToken: hasBackendToken ?? this.hasBackendToken,
      hasHomeAssistantToken:
          hasHomeAssistantToken ?? this.hasHomeAssistantToken,
      hasPcAgentToken: hasPcAgentToken ?? this.hasPcAgentToken,
    );
  }
}
