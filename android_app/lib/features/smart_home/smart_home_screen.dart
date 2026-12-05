import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/jarvis_theme.dart';
import '../../core/widgets/jarvis_widgets.dart';
import 'smart_home_provider.dart';

class SmartHomeScreen extends ConsumerWidget {
  const SmartHomeScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  Future<void> _sendTtsDialog(
    BuildContext context,
    WidgetRef ref,
    SmartDevice device,
  ) async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: JarvisColors.surface,
        title: Text('Umumkan di ${device.name}'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'Tulis pesan suara...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () async {
              final msg = ctrl.text.trim();
              if (msg.isEmpty) return;
              Navigator.pop(ctx);
              await ref.read(smartHomeProvider.notifier).callService(
                domain: 'tts',
                service: 'speak',
                entityId: device.entityId,
                data: {'message': msg},
              );
            },
            child: const Text('Kirim'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncHome = ref.watch(smartHomeProvider);

    return RefreshIndicator(
      color: JarvisColors.cyan,
      onRefresh: () => ref.read(smartHomeProvider.notifier).refresh(),
      child: asyncHome.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: JarvisColors.cyan),
        ),
        error: (err, _) => Center(
          child: Text('Error: $err',
              style: const TextStyle(color: JarvisColors.offline)),
        ),
        data: (homeState) {
          if (!homeState.configured) {
            return ModulePhaseNotice(
              icon: Icons.home_outlined,
              title: 'Smart Home Controller',
              phaseLabel: 'HOME ASSISTANT',
              description:
                  'Home Assistant URL dan Long-Lived Token belum diatur. Tambahkan di Settings untuk menemukan lampu, kipas, speaker, dan automasi.',
              actionLabel: 'Configure Home Assistant',
              onAction: onOpenSettings,
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'SMART HOME',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: JarvisColors.cyan,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, color: JarvisColors.cyan),
                    onPressed: () =>
                        ref.read(smartHomeProvider.notifier).refresh(),
                  ),
                ],
              ),
              if (homeState.errorMessage != null) ...[
                JarvisCard(
                  borderColor: JarvisColors.warning,
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          color: JarvisColors.warning),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          homeState.errorMessage!,
                          style: const TextStyle(
                              color: JarvisColors.textPrimary, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (homeState.devices.isEmpty)
                const JarvisCard(
                  child: Text(
                    'Tidak ada perangkat yang terdeteksi dari Home Assistant.',
                    style: TextStyle(color: JarvisColors.textSecondary),
                  ),
                )
              else
                ...homeState.devices.map((device) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: JarvisCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _iconForDomain(device.domain),
                                color: device.isOn
                                    ? JarvisColors.cyan
                                    : JarvisColors.textMuted,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      device.name,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: JarvisColors.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${device.entityId} • ${device.state.toUpperCase()}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: JarvisColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (device.domain == 'automation' ||
                                  device.domain == 'scene')
                                FilledButton(
                                  onPressed: () => ref
                                      .read(smartHomeProvider.notifier)
                                      .callService(
                                        domain: device.domain,
                                        service: device.domain == 'automation'
                                            ? 'trigger'
                                            : 'turn_on',
                                        entityId: device.entityId,
                                      ),
                                  child: const Text('Run'),
                                )
                              else if (device.domain == 'media_player')
                                IconButton(
                                  tooltip: 'Kirim Pengumuman TTS',
                                  icon: const Icon(Icons.campaign_outlined,
                                      color: JarvisColors.cyan),
                                  onPressed: () =>
                                      _sendTtsDialog(context, ref, device),
                                )
                              else
                                Switch(
                                  value: device.isOn,
                                  onChanged: (val) => ref
                                      .read(smartHomeProvider.notifier)
                                      .callService(
                                        domain: device.domain,
                                        service: val ? 'turn_on' : 'turn_off',
                                        entityId: device.entityId,
                                      ),
                                ),
                            ],
                          ),
                          if (device.domain == 'light' &&
                              device.supportsBrightness &&
                              device.brightness != null)
                            Slider(
                              value: device.brightness!.toDouble().clamp(0, 255),
                              min: 0,
                              max: 255,
                              onChangeEnd: (val) => ref
                                  .read(smartHomeProvider.notifier)
                                  .callService(
                                    domain: 'light',
                                    service: 'turn_on',
                                    entityId: device.entityId,
                                    data: {'brightness': val.round()},
                                  ),
                              onChanged: (_) {},
                            ),
                          if (device.domain == 'fan' &&
                              device.supportsPercentage &&
                              device.percentage != null)
                            Slider(
                              value: device.percentage!.toDouble().clamp(0, 100),
                              min: 0,
                              max: 100,
                              divisions: 4,
                              onChangeEnd: (val) => ref
                                  .read(smartHomeProvider.notifier)
                                  .callService(
                                    domain: 'fan',
                                    service: 'set_percentage',
                                    entityId: device.entityId,
                                    data: {'percentage': val.round()},
                                  ),
                              onChanged: (_) {},
                            ),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }

  IconData _iconForDomain(String domain) {
    return switch (domain) {
      'light' => Icons.lightbulb_outline,
      'fan' => Icons.air,
      'media_player' => Icons.speaker_outlined,
      'automation' || 'scene' => Icons.auto_awesome_outlined,
      _ => Icons.power_settings_new,
    };
  }
}
