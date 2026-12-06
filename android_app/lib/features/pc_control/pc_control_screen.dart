import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/connectivity_service.dart';
import '../../core/theme/jarvis_theme.dart';
import '../../core/widgets/jarvis_widgets.dart';
import 'pc_control_provider.dart';
import 'remote_desktop_screen.dart';

class PcControlScreen extends ConsumerStatefulWidget {
  const PcControlScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<PcControlScreen> createState() => _PcControlScreenState();
}

class _PcControlScreenState extends ConsumerState<PcControlScreen> {
  int _section = 0; // 0 = PC Control, 1 = Server Management
  Timer? _telemetryTimer;

  @override
  void initState() {
    super.initState();
    // Silent real-time telemetry refresh every 4 seconds (no loading spinner flicker).
    _telemetryTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) {
        ref.read(pcControlProvider.notifier).refresh(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _telemetryTimer?.cancel();
    super.dispose();
  }

  Future<void> _confirmPowerAction(String action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: JarvisColors.surface,
        title: Text('Konfirmasi ${action.toUpperCase()}'),
        content: Text(
          'Apakah Anda yakin ingin menjalankan "$action" pada PC target?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: JarvisColors.offline),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Jalankan'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(pcControlProvider.notifier).sendPowerAction(action);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Perintah $action dikirim.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: $e')),
        );
      }
    }
  }

  String _formatUptime(int? seconds) {
    if (seconds == null) return '-';
    final d = Duration(seconds: seconds);
    return '${d.inHours}h ${d.inMinutes % 60}m';
  }

  @override
  Widget build(BuildContext context) {
    final asyncPc = ref.watch(pcControlProvider);

    return RefreshIndicator(
      color: JarvisColors.cyan,
      onRefresh: () => ref.read(pcControlProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('PC Control')),
                  ButtonSegment(value: 1, label: Text('Servers')),
                ],
                selected: {_section},
                onSelectionChanged: (s) => setState(() => _section = s.first),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, color: JarvisColors.cyan),
                onPressed: () => ref.read(pcControlProvider.notifier).refresh(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          asyncPc.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: JarvisColors.cyan),
              ),
            ),
            error: (err, _) => JarvisCard(
              borderColor: JarvisColors.offline,
              child: Text('Error: $err'),
            ),
            data: (pc) {
              if (!pc.configured) {
                return ModulePhaseNotice(
                  icon: Icons.computer_outlined,
                  title: 'PC & Server Control',
                  phaseLabel: 'TARGET PC',
                  description:
                      'PC Agent belum terhubung. Pastikan DIAN Backend atau PC Agent aktif.',
                  actionLabel: 'Buka Settings',
                  onAction: widget.onOpenSettings,
                );
              }

              if (_section == 1) {
                return _ServersSection(serversData: pc.serversData);
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  JarvisCard(
                    child: Row(
                      children: [
                        const Icon(Icons.computer,
                            color: JarvisColors.cyan, size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pc.pcName,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: JarvisColors.textPrimary,
                                ),
                              ),
                              if (pc.statusMessage != null)
                                Text(
                                  pc.statusMessage!,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: JarvisColors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        StatusBadge(
                          health: pc.online
                              ? ConnectionHealth.online
                              : ConnectionHealth.offline,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  JarvisCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'REMOTE DESKTOP & MEDIA CONTROL',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: JarvisColors.cyan,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: pc.online
                              ? () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => RemoteDesktopScreen(
                                        pcName: pc.pcName,
                                      ),
                                    ),
                                  );
                                }
                              : null,
                          icon: const Icon(Icons.desktop_windows_outlined),
                          label: const Text(
                              'Buka Remote Desktop (Spacedesk Mode)'),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            IconButton.outlined(
                              tooltip: 'Previous Track',
                              onPressed: pc.online
                                  ? () => ref
                                      .read(pcControlProvider.notifier)
                                      .sendRemoteInput('key_combo', payload: {
                                        'keys': ['prev_track']
                                      })
                                  : null,
                              icon: const Icon(Icons.skip_previous),
                            ),
                            IconButton.filled(
                              tooltip: 'Play / Pause',
                              onPressed: pc.online
                                  ? () => ref
                                      .read(pcControlProvider.notifier)
                                      .sendRemoteInput('key_combo', payload: {
                                        'keys': ['play_pause']
                                      })
                                  : null,
                              icon: const Icon(Icons.play_arrow),
                            ),
                            IconButton.outlined(
                              tooltip: 'Next Track',
                              onPressed: pc.online
                                  ? () => ref
                                      .read(pcControlProvider.notifier)
                                      .sendRemoteInput('key_combo', payload: {
                                        'keys': ['next_track']
                                      })
                                  : null,
                              icon: const Icon(Icons.skip_next),
                            ),
                            IconButton.outlined(
                              tooltip: 'Volume Down',
                              onPressed: pc.online
                                  ? () => ref
                                      .read(pcControlProvider.notifier)
                                      .sendRemoteInput('key_combo', payload: {
                                        'keys': ['volume_down']
                                      })
                                  : null,
                              icon: const Icon(Icons.volume_down),
                            ),
                            IconButton.outlined(
                              tooltip: 'Volume Up',
                              onPressed: pc.online
                                  ? () => ref
                                      .read(pcControlProvider.notifier)
                                      .sendRemoteInput('key_combo', payload: {
                                        'keys': ['volume_up']
                                      })
                                  : null,
                              icon: const Icon(Icons.volume_up),
                            ),
                            IconButton.outlined(
                              tooltip: 'Mute',
                              onPressed: pc.online
                                  ? () => ref
                                      .read(pcControlProvider.notifier)
                                      .sendRemoteInput('key_combo', payload: {
                                        'keys': ['volume_mute']
                                      })
                                  : null,
                              icon: const Icon(Icons.volume_off),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        final msg = await ref
                            .read(pcControlProvider.notifier)
                            .sendWakeOnLan();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text(msg)));
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text('$e')));
                        }
                      }
                    },
                    icon: const Icon(Icons.power_settings_new),
                    label: const Text('Wake-on-LAN (Magic Packet)'),
                  ),
                  const SizedBox(height: 12),
                  JarvisCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SYSTEM TELEMETRY',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: JarvisColors.cyan,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _MetricRow(
                          label: 'CPU Usage',
                          value: pc.cpuPercent != null
                              ? '${pc.cpuPercent!.toStringAsFixed(1)}%'
                              : '-',
                        ),
                        _MetricRow(
                          label: 'RAM Usage',
                          value: pc.ramPercent != null
                              ? '${pc.ramPercent!.toStringAsFixed(1)}% (${pc.ramUsedGb}/${pc.ramTotalGb} GB)'
                              : '-',
                        ),
                        _MetricRow(
                          label: 'Disk Usage',
                          value: pc.diskPercent != null
                              ? '${pc.diskPercent!.toStringAsFixed(1)}% (${pc.diskFreeGb} GB free)'
                              : '-',
                        ),
                        _MetricRow(
                          label: 'Uptime',
                          value: _formatUptime(pc.uptimeSeconds),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  JarvisCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'POWER MANAGEMENT (WITH CONFIRMATION)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: JarvisColors.cyan,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: pc.online
                                  ? () => _confirmPowerAction('sleep')
                                  : null,
                              icon: const Icon(Icons.bedtime_outlined),
                              label: const Text('Sleep'),
                            ),
                            OutlinedButton.icon(
                              onPressed: pc.online
                                  ? () => _confirmPowerAction('restart')
                                  : null,
                              icon: const Icon(Icons.restart_alt),
                              label: const Text('Restart'),
                            ),
                            OutlinedButton.icon(
                              onPressed: pc.online
                                  ? () => _confirmPowerAction('shutdown')
                                  : null,
                              icon: const Icon(Icons.power_off_outlined),
                              label: const Text('Shutdown'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: JarvisColors.textSecondary)),
          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
              color: JarvisColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ServersSection extends StatelessWidget {
  const _ServersSection({required this.serversData});

  final Map<String, dynamic>? serversData;

  @override
  Widget build(BuildContext context) {
    if (serversData == null) {
      return const JarvisCard(
        child: Text(
          'Hubungkan DIAN Backend untuk memonitor Pterodactyl & Minecraft server.',
          style: TextStyle(color: JarvisColors.textSecondary),
        ),
      );
    }

    final ptero = (serversData!['pterodactyl'] as List?) ?? [];
    final mc = (serversData!['minecraft'] as List?) ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        JarvisCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'PTERODACTYL SERVERS',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: JarvisColors.cyan,
                ),
              ),
              const SizedBox(height: 8),
              if (ptero.isEmpty)
                const Text('Tidak ada server Pterodactyl terkonfigurasi.',
                    style: TextStyle(color: JarvisColors.textSecondary))
              else
                ...ptero.map((s) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${s['name']}'),
                      subtitle: Text('Node: ${s['node'] ?? '-'}'),
                      trailing: Text('${s['status']}'),
                    )),
            ],
          ),
        ),
        const SizedBox(height: 12),
        JarvisCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'MINECRAFT SERVERS',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: JarvisColors.cyan,
                ),
              ),
              const SizedBox(height: 8),
              if (mc.isEmpty)
                const Text('Tidak ada server Minecraft terkonfigurasi.',
                    style: TextStyle(color: JarvisColors.textSecondary))
              else
                ...mc.map((s) {
                  final online = (s['online'] as bool?) ?? false;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${s['address']}'),
                    subtitle: Text(
                      online
                          ? 'Players: ${s['players_online']}/${s['players_max']} • ${s['latency_ms']} ms'
                          : 'Offline',
                    ),
                    trailing: StatusBadge(
                      health: online
                          ? ConnectionHealth.online
                          : ConnectionHealth.offline,
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}
