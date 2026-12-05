import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/connectivity_service.dart';
import '../../core/theme/jarvis_theme.dart';
import '../../core/widgets/jarvis_widgets.dart';
import 'pc_control_provider.dart';

class PcControlScreen extends ConsumerStatefulWidget {
  const PcControlScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<PcControlScreen> createState() => _PcControlScreenState();
}

class _PcControlScreenState extends ConsumerState<PcControlScreen> {
  int _section = 0; // 0 = PC Control, 1 = Server Management
  bool _liveScreen = false;
  Uint8List? _screenFrame;
  Timer? _screenTimer;
  bool _fetchingFrame = false;
  final _typeCtrl = TextEditingController();

  @override
  void dispose() {
    _screenTimer?.cancel();
    _typeCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchSingleFrame() async {
    if (_fetchingFrame || !mounted) return;
    _fetchingFrame = true;
    try {
      final bytes =
          await ref.read(pcControlProvider.notifier).fetchScreenFrame();
      if (mounted && bytes != null) {
        setState(() => _screenFrame = bytes);
      }
    } finally {
      _fetchingFrame = false;
    }
  }

  void _toggleLiveScreen() {
    if (_liveScreen) {
      _screenTimer?.cancel();
      setState(() => _liveScreen = false);
    } else {
      setState(() => _liveScreen = true);
      _fetchSingleFrame();
      _screenTimer?.cancel();
      _screenTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
        if (_liveScreen && mounted) {
          _fetchSingleFrame();
        }
      });
    }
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
                icon: const Icon(Icons.settings_outlined, color: JarvisColors.cyan),
                tooltip: 'Atur Koneksi PC',
                onPressed: widget.onOpenSettings,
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
                      'IP, MAC Address (WoL), atau DIAN Backend belum dikonfigurasi. Atur di Settings.',
                  actionLabel: 'Configure Target PC',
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
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'PC SCREEN MIRRORING',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                                color: JarvisColors.cyan,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Ambil 1 Frame',
                                  onPressed:
                                      pc.online ? _fetchSingleFrame : null,
                                  icon: const Icon(Icons.camera_alt_outlined,
                                      size: 20),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed:
                                      pc.online ? _toggleLiveScreen : null,
                                  icon: Icon(
                                    _liveScreen
                                        ? Icons.stop
                                        : Icons.play_arrow,
                                    size: 18,
                                  ),
                                  label: Text(_liveScreen ? 'Stop' : 'Live'),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_screenFrame == null)
                          Container(
                            height: 160,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: JarvisColors.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: JarvisColors.border),
                            ),
                            child: Text(
                              pc.online
                                  ? 'Tekan "Live" atau ikon kamera untuk melihat layar PC.'
                                  : 'PC sedang offline.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                color: JarvisColors.textSecondary,
                              ),
                            ),
                          )
                        else ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: LayoutBuilder(
                                builder: (ctx, box) => GestureDetector(
                                  onTapUp: (details) {
                                    final xr = (details.localPosition.dx /
                                            box.maxWidth)
                                        .clamp(0.0, 1.0);
                                    final yr = (details.localPosition.dy /
                                            box.maxHeight)
                                        .clamp(0.0, 1.0);
                                    ref
                                        .read(pcControlProvider.notifier)
                                        .sendMirrorInput(
                                      'click',
                                      payload: {'x_ratio': xr, 'y_ratio': yr},
                                    );
                                  },
                                  onLongPressStart: (details) {
                                    final xr = (details.localPosition.dx /
                                            box.maxWidth)
                                        .clamp(0.0, 1.0);
                                    final yr = (details.localPosition.dy /
                                            box.maxHeight)
                                        .clamp(0.0, 1.0);
                                    ref
                                        .read(pcControlProvider.notifier)
                                        .sendMirrorInput(
                                      'right_click',
                                      payload: {'x_ratio': xr, 'y_ratio': yr},
                                    );
                                  },
                                  child: Image.memory(
                                    _screenFrame!,
                                    gaplessPlayback: true,
                                    fit: BoxFit.fill,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Ketuk layar untuk klik kiri • Tahan untuk klik kanan',
                            style: TextStyle(
                              fontSize: 11,
                              color: JarvisColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _typeCtrl,
                                  decoration: const InputDecoration(
                                    hintText: 'Ketik teks ke PC...',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filled(
                                tooltip: 'Kirim Teks',
                                onPressed: () {
                                  final txt = _typeCtrl.text;
                                  if (txt.isEmpty) return;
                                  _typeCtrl.clear();
                                  ref
                                      .read(pcControlProvider.notifier)
                                      .sendMirrorInput(
                                    'type_text',
                                    payload: {'text': txt},
                                  );
                                },
                                icon: const Icon(Icons.send, size: 18),
                              ),
                              IconButton.outlined(
                                tooltip: 'Enter',
                                onPressed: () => ref
                                    .read(pcControlProvider.notifier)
                                    .sendMirrorInput('key_enter'),
                                icon: const Icon(Icons.keyboard_return,
                                    size: 18),
                              ),
                              IconButton.outlined(
                                tooltip: 'Backspace',
                                onPressed: () => ref
                                    .read(pcControlProvider.notifier)
                                    .sendMirrorInput('key_backspace'),
                                icon: const Icon(Icons.backspace_outlined,
                                    size: 18),
                              ),
                            ],
                          ),
                        ],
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
          'Hubungkan DIAN Backend di Settings untuk memonitor Pterodactyl & Minecraft server.',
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
