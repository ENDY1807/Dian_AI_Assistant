import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/jarvis_theme.dart';
import '../../core/widgets/jarvis_widgets.dart';
import '../home/home_status_provider.dart';
import 'settings_provider.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _weatherCityCtrl = TextEditingController();
  final _pcNameCtrl = TextEditingController();
  final _pcIpCtrl = TextEditingController();
  final _pcMacCtrl = TextEditingController();
  final _pcTokenCtrl = TextEditingController();
  bool _hydrated = false;
  bool _savingPc = false;

  @override
  void dispose() {
    _weatherCityCtrl.dispose();
    _pcNameCtrl.dispose();
    _pcIpCtrl.dispose();
    _pcMacCtrl.dispose();
    _pcTokenCtrl.dispose();
    super.dispose();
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
        if (!_hydrated) {
          _weatherCityCtrl.text = settings.weatherCity;
          _pcNameCtrl.text = settings.pcName;
          _pcIpCtrl.text = settings.pcIp;
          _pcMacCtrl.text = settings.pcMac;
          _hydrated = true;
        }
        return ListView(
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
                    'Device Optimization (Redmi 9A • 3 GB RAM)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: JarvisColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _weatherCityCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Kota Cuaca (kosong/Auto = lokasi HP)',
                            hintText: 'Bandung',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          await ref
                              .read(settingsProvider.notifier)
                              .updateVoiceSettings(
                                weatherCity: _weatherCityCtrl.text,
                              );
                          await ref.read(homeStatusProvider.notifier).refresh();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Kota cuaca diperbarui.')),
                            );
                          }
                        },
                        child: const Text('Terapkan'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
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
                    'Koneksi PC Target (Windows 11 / WoL)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: JarvisColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _pcNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama PC',
                      hintText: 'Dell OptiPlex 3080',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _pcIpCtrl,
                    decoration: const InputDecoration(
                      labelText: 'IP Address PC (LAN / ZeroTier)',
                      hintText: '192.168.1.6',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _pcMacCtrl,
                    decoration: const InputDecoration(
                      labelText: 'MAC Address PC (Wake-on-LAN)',
                      hintText: '70:B5:E8:4C:3F:A2',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _pcTokenCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: settings.hasPcAgentToken
                          ? 'PC Agent Token (Tersimpan — isi untuk ganti)'
                          : 'PC Agent Token',
                      hintText: 'Samakan dengan PC_AGENT_TOKEN di pc_agent/.env',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _savingPc
                        ? null
                        : () async {
                            setState(() => _savingPc = true);
                            try {
                              await ref
                                  .read(settingsProvider.notifier)
                                  .saveConnectionSettings(
                                    backendUrl: settings.backendUrl,
                                    homeAssistantUrl: settings.homeAssistantUrl,
                                    pcName: _pcNameCtrl.text,
                                    pcIp: _pcIpCtrl.text,
                                    pcMac: _pcMacCtrl.text,
                                    pcAgentToken: _pcTokenCtrl.text,
                                  );
                              _pcTokenCtrl.clear();
                              await ref
                                  .read(homeStatusProvider.notifier)
                                  .refresh();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Koneksi PC disimpan & dicek.'),
                                  ),
                                );
                              }
                            } finally {
                              if (mounted) setState(() => _savingPc = false);
                            }
                          },
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_savingPc ? 'Menyimpan...' : 'Simpan Koneksi PC'),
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
                          value: 'id-ID',
                          child: Text('Bahasa Indonesia (id-ID)')),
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
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () async {
                await ref
                    .read(settingsProvider.notifier)
                    .clearActivityLogs();
                await ref.read(homeStatusProvider.notifier).refresh();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Local activity logs cleared.')),
                  );
                }
              },
              icon: const Icon(Icons.cleaning_services_outlined),
              label: const Text('Clear Local Activity Logs'),
            ),
          ],
        );
      },
    );
  }
}
