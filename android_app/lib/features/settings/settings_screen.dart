import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/jarvis_theme.dart';
import '../../core/voice/voice_service.dart';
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
  bool _hydrated = false;
  List<Map<String, String>> _voices = const [];
  String _loadedLocale = '';

  void _ensureVoicesLoaded(String locale) {
    if (_loadedLocale == locale) return;
    _loadedLocale = locale;
    ref.read(voiceServiceProvider).getAvailableVoices(locale).then((list) {
      if (mounted) {
        setState(() => _voices = list);
      }
    });
  }

  @override
  void dispose() {
    _weatherCityCtrl.dispose();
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
                            .updateVoiceSettings(voiceLocale: v, voiceName: '');
                        _ensureVoicesLoaded(v);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  Builder(builder: (context) {
                    _ensureVoicesLoaded(settings.voiceLocale);
                    final hasSelected = _voices
                        .any((v) => v['name'] == settings.voiceName);
                    final currentVoice =
                        hasSelected ? settings.voiceName : '';
                    return DropdownButtonFormField<String>(
                      initialValue: currentVoice,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Pilihan Voice AI',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Auto Cowok HD (Default)'),
                        ),
                        ..._voices.map(
                          (v) => DropdownMenuItem(
                            value: v['name'] ?? '',
                            child: Text(
                              v['label'] ?? v['name'] ?? '',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          ref
                              .read(settingsProvider.notifier)
                              .updateVoiceSettings(voiceName: v);
                        }
                      },
                    );
                  }),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('Cowok Santai'),
                        onPressed: () {
                          final male = _voices.firstWhere(
                            (v) =>
                                (v['label'] ?? '').startsWith('Cowok'),
                            orElse: () => const {'name': ''},
                          );
                          ref
                              .read(settingsProvider.notifier)
                              .updateVoiceSettings(
                                voiceName: male['name'] ?? '',
                                voiceRate: 0.52,
                                voicePitch: 0.98,
                              );
                        },
                      ),
                      ActionChip(
                        label: const Text('Cowok Berat'),
                        onPressed: () {
                          final male = _voices.firstWhere(
                            (v) =>
                                (v['label'] ?? '').startsWith('Cowok'),
                            orElse: () => const {'name': ''},
                          );
                          ref
                              .read(settingsProvider.notifier)
                              .updateVoiceSettings(
                                voiceName: male['name'] ?? '',
                                voiceRate: 0.50,
                                voicePitch: 0.88,
                              );
                        },
                      ),
                      ActionChip(
                        label: const Text('Cewek Natural'),
                        onPressed: () {
                          final female = _voices.firstWhere(
                            (v) =>
                                (v['label'] ?? '').startsWith('Cewek'),
                            orElse: () => const {'name': ''},
                          );
                          ref
                              .read(settingsProvider.notifier)
                              .updateVoiceSettings(
                                voiceName: female['name'] ?? '',
                                voiceRate: 0.52,
                                voicePitch: 1.02,
                              );
                        },
                      ),
                      ActionChip(
                        label: const Text('Cepat & Ringkas'),
                        onPressed: () => ref
                            .read(settingsProvider.notifier)
                            .updateVoiceSettings(
                              voiceRate: 0.58,
                              voicePitch: 1.00,
                            ),
                      ),
                    ],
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
                    'Voice Pitch: ${settings.voicePitch.toStringAsFixed(2)}',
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
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => ref.read(voiceServiceProvider).speak(
                            'Halo Endy, ini tes suara DIAN. Semua sistem PC dan game siap dijalankan.',
                            settings,
                          ),
                      icon: const Icon(Icons.volume_up, size: 16),
                      label: const Text('Tes Suara AI'),
                    ),
                  ),
                  const SizedBox(height: 8),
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
