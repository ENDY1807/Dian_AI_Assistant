import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/jarvis_theme.dart';
import '../../core/widgets/jarvis_widgets.dart';
import '../home/home_status_provider.dart';
import 'settings_model.dart';
import 'settings_provider.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _backendUrlCtrl = TextEditingController();
  final _backendTokenCtrl = TextEditingController();
  final _haUrlCtrl = TextEditingController();
  final _haTokenCtrl = TextEditingController();
  final _pcNameCtrl = TextEditingController();
  final _pcIpCtrl = TextEditingController();
  final _pcMacCtrl = TextEditingController();
  final _pcTokenCtrl = TextEditingController();
  final _weatherCityCtrl = TextEditingController();

  bool _hydrated = false;
  bool _isSaving = false;

  @override
  void dispose() {
    _backendUrlCtrl.dispose();
    _backendTokenCtrl.dispose();
    _haUrlCtrl.dispose();
    _haTokenCtrl.dispose();
    _pcNameCtrl.dispose();
    _pcIpCtrl.dispose();
    _pcMacCtrl.dispose();
    _pcTokenCtrl.dispose();
    _weatherCityCtrl.dispose();
    super.dispose();
  }

  void _hydrateOnce(JarvisSettings s) {
    if (_hydrated) return;
    _backendUrlCtrl.text = s.backendUrl;
    _haUrlCtrl.text = s.homeAssistantUrl;
    _pcNameCtrl.text = s.pcName;
    _pcIpCtrl.text = s.pcIp;
    _pcMacCtrl.text = s.pcMac;
    _weatherCityCtrl.text = s.weatherCity;
    _hydrated = true;
  }

  String? _validateOptionalUrl(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    final uri = Uri.tryParse(v);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      return 'Enter a valid URL (e.g. https://100.x.y.z:8000)';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    try {
      await ref.read(settingsProvider.notifier).saveConnectionSettings(
            backendUrl: _backendUrlCtrl.text,
            homeAssistantUrl: _haUrlCtrl.text,
            pcName: _pcNameCtrl.text,
            pcIp: _pcIpCtrl.text,
            pcMac: _pcMacCtrl.text,
            backendToken: _backendTokenCtrl.text,
            homeAssistantToken: _haTokenCtrl.text,
            pcAgentToken: _pcTokenCtrl.text,
          );
      _backendTokenCtrl.clear();
      _haTokenCtrl.clear();
      _pcTokenCtrl.clear();
      await ref.read(settingsProvider.notifier).updateVoiceSettings(
            weatherCity: _weatherCityCtrl.text,
          );
      await ref.read(homeStatusProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Settings saved securely.'),
            backgroundColor: JarvisColors.surfaceElevated,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save settings: $e'),
            backgroundColor: JarvisColors.offline,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsProvider);

    return settingsAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: JarvisColors.cyan),
      ),
      error: (err, _) => Center(
        child: Text(
          'Failed to load settings: $err',
          style: const TextStyle(color: JarvisColors.offline),
        ),
      ),
      data: (settings) {
        _hydrateOnce(settings);
        return Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              const Text(
                'SYSTEM SETTINGS',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: JarvisColors.cyan,
                ),
              ),
              const SizedBox(height: 12),
              JarvisCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'DIAN Backend & AI Engine',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _backendUrlCtrl,
                      validator: _validateOptionalUrl,
                      decoration: const InputDecoration(
                        labelText: 'Backend URL (HTTPS/Tailscale/LAN)',
                        hintText: 'https://100.64.0.10:8000',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _backendTokenCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: settings.hasBackendToken
                            ? 'Backend Token (Saved in Keystore — enter to replace)'
                            : 'Backend API Token',
                        suffixIcon: settings.hasBackendToken
                            ? IconButton(
                                tooltip: 'Clear saved token',
                                icon: const Icon(Icons.delete_outline,
                                    color: JarvisColors.offline),
                                onPressed: () => ref
                                    .read(settingsProvider.notifier)
                                    .clearToken(
                                      AppConstants.secureBackendToken,
                                      'Backend',
                                    ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              JarvisCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Home Assistant',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _haUrlCtrl,
                      validator: _validateOptionalUrl,
                      decoration: const InputDecoration(
                        labelText: 'Home Assistant URL',
                        hintText: 'http://192.168.1.50:8123',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _haTokenCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: settings.hasHomeAssistantToken
                            ? 'HA Token (Saved in Keystore — enter to replace)'
                            : 'Long-Lived Access Token',
                        suffixIcon: settings.hasHomeAssistantToken
                            ? IconButton(
                                tooltip: 'Clear saved token',
                                icon: const Icon(Icons.delete_outline,
                                    color: JarvisColors.offline),
                                onPressed: () => ref
                                    .read(settingsProvider.notifier)
                                    .clearToken(
                                      AppConstants.secureHomeAssistantToken,
                                      'Home Assistant',
                                    ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              JarvisCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Target PC (Windows 11 / WoL)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _pcNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'PC Name',
                        hintText: 'Dell OptiPlex 3080',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _pcIpCtrl,
                      decoration: const InputDecoration(
                        labelText: 'PC IP Address',
                        hintText: '192.168.1.100',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _pcMacCtrl,
                      decoration: const InputDecoration(
                        labelText: 'PC MAC Address (Wake-on-LAN)',
                        hintText: 'AA:BB:CC:DD:EE:FF',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _pcTokenCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: settings.hasPcAgentToken
                            ? 'PC Agent Token (Saved — enter to replace)'
                            : 'PC Agent Token',
                        suffixIcon: settings.hasPcAgentToken
                            ? IconButton(
                                tooltip: 'Clear saved token',
                                icon: const Icon(Icons.delete_outline,
                                    color: JarvisColors.offline),
                                onPressed: () => ref
                                    .read(settingsProvider.notifier)
                                    .clearToken(
                                      AppConstants.securePcAgentToken,
                                      'PC Agent',
                                    ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              JarvisCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Device Optimization (Redmi 9A • 3 GB RAM)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _weatherCityCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Kota Cuaca (Open-Meteo)',
                        hintText: 'Jakarta',
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Low-RAM Mode'),
                      subtitle: const Text(
                          'Disables glow shadows and heavy transitions'),
                      value: settings.lowRamMode,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updatePerformanceFlags(lowRamMode: v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Reduce Animations'),
                      subtitle: const Text('Saves CPU and battery'),
                      value: settings.reduceAnimations,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updatePerformanceFlags(reduceAnimations: v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Force Offline Mode'),
                      subtitle: const Text(
                          'Disable all remote health checks and API calls'),
                      value: settings.offlineModeForced,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updatePerformanceFlags(offlineModeForced: v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              JarvisCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Voice Assistant (DIAN • Young Adult Male)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: settings.voiceLocale,
                      decoration: const InputDecoration(
                        labelText: 'Primary Language',
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'id-ID', child: Text('Bahasa Indonesia (id-ID)')),
                        DropdownMenuItem(
                            value: 'en-US', child: Text('English (en-US)')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          ref
                              .read(settingsProvider.notifier)
                              .updateVoiceSettings(voiceLocale: v);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Speaking Speed: ${settings.voiceRate.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontSize: 12, color: JarvisColors.textSecondary),
                    ),
                    Slider(
                      value: settings.voiceRate,
                      min: 0.30,
                      max: 0.75,
                      divisions: 9,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updateVoiceSettings(voiceRate: v),
                    ),
                    Text(
                      'Voice Pitch (Male 20s): ${settings.voicePitch.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontSize: 12, color: JarvisColors.textSecondary),
                    ),
                    Slider(
                      value: settings.voicePitch,
                      min: 0.75,
                      max: 1.15,
                      divisions: 8,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updateVoiceSettings(voicePitch: v),
                    ),
                    Text(
                      'Volume: ${(settings.voiceVolume * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 12, color: JarvisColors.textSecondary),
                    ),
                    Slider(
                      value: settings.voiceVolume,
                      min: 0.1,
                      max: 1.0,
                      divisions: 9,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updateVoiceSettings(voiceVolume: v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Always-On Mic (Hands-Free)'),
                      subtitle: const Text(
                          'Mic terus mendengar; bilang "jangan mendengar dulu" untuk jeda'),
                      value: settings.alwaysListen,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updateVoiceSettings(alwaysListen: v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Wake Word "Hey Dian" (Lanjutan)'),
                      subtitle: const Text(
                          'Matikan untuk hemat baterai & RAM di Redmi 9A'),
                      value: settings.wakeWordEnabled,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updateVoiceSettings(wakeWordEnabled: v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _isSaving ? null : _save,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_isSaving ? 'Saving...' : 'Save Configuration'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await ref
                      .read(settingsProvider.notifier)
                      .clearActivityLogs();
                  await ref.read(homeStatusProvider.notifier).refresh();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Local activity logs cleared.')),
                    );
                  }
                },
                icon: const Icon(Icons.cleaning_services_outlined),
                label: const Text('Clear Local Activity Logs'),
              ),
            ],
          ),
        );
      },
    );
  }
}
