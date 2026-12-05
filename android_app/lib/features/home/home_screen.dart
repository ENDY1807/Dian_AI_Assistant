import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/local_database.dart';
import '../../core/network/connectivity_service.dart';
import '../../core/theme/jarvis_theme.dart';
import '../../core/voice/voice_service.dart';
import '../../core/widgets/jarvis_widgets.dart';
import '../settings/settings_provider.dart';
import 'home_status_provider.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.onNavigateTab,
  });

  final ValueChanged<int> onNavigateTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    final statusAsync = ref.watch(homeStatusProvider);
    final voiceState = ref.watch(continuousVoiceProvider);
    final lowRamMode = settingsAsync.value?.lowRamMode ?? true;
    final pcName = settingsAsync.value?.pcName ?? 'Dell OptiPlex 3080';

    return RefreshIndicator(
      color: JarvisColors.cyan,
      onRefresh: () => ref.read(homeStatusProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _HeaderCard(
            lowRamMode: lowRamMode,
            onRefresh: () => ref.read(homeStatusProvider.notifier).refresh(),
          ),
          const SizedBox(height: 12),
          _ContinuousMicCard(
            voiceState: voiceState,
            lowRamMode: lowRamMode,
            onToggle: () =>
                ref.read(continuousVoiceProvider.notifier).toggleMic(),
          ),
          const SizedBox(height: 12),
          statusAsync.when(
            loading: () => const JarvisCard(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Column(
                  children: [
                    CircularProgressIndicator(color: JarvisColors.cyan),
                    SizedBox(height: 12),
                    Text(
                      'Checking system status...',
                      style: TextStyle(color: JarvisColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            error: (err, _) => JarvisCard(
              borderColor: JarvisColors.offline,
              child: Row(
                children: [
                  const Icon(Icons.error_outline, color: JarvisColors.offline),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Failed to read system status: $err',
                      style: const TextStyle(color: JarvisColors.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
            data: (dashboard) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!dashboard.isNetworkOnline) ...[
                  _OfflineBanner(networkLabel: dashboard.networkLabel),
                  const SizedBox(height: 12),
                ],
                _WeatherAndAiLimitRow(
                  weather: dashboard.weather,
                  aiUsage: dashboard.aiUsage,
                  isOnline: dashboard.isNetworkOnline,
                ),
                const SizedBox(height: 12),
                _StatusGrid(
                  dashboard: dashboard,
                  pcName: pcName,
                  lowRamMode: lowRamMode,
                  onNavigateTab: onNavigateTab,
                ),
                const SizedBox(height: 12),
                _PcNotificationsCard(
                  notifications: dashboard.pcNotifications,
                  pcName: pcName,
                  onOpenPc: () => onNavigateTab(3),
                ),
                const SizedBox(height: 12),
                _RecentActivityCard(
                  logs: dashboard.recentLogs,
                  onOpenSettings: () => onNavigateTab(5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.lowRamMode,
    required this.onRefresh,
  });

  final bool lowRamMode;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return JarvisCard(
      enableGlow: !lowRamMode,
      borderColor: JarvisColors.cyan.withValues(alpha: 0.45),
      child: Row(
        children: [
          JarvisLogo(size: 48, showGlow: !lowRamMode),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppConstants.appTitle,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.0,
                    color: JarvisColors.cyan,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  AppConstants.appTagline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: JarvisColors.textSecondary,
                  ),
                ),
                SizedBox(height: 4),
                _LiveClockWidget(),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh system status',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh, color: JarvisColors.cyan),
          ),
        ],
      ),
    );
  }
}

/// Isolated 1-second clock widget so the rest of the dashboard never rebuilds.
class _LiveClockWidget extends StatefulWidget {
  const _LiveClockWidget();

  @override
  State<_LiveClockWidget> createState() => _LiveClockWidgetState();
}

class _LiveClockWidgetState extends State<_LiveClockWidget> {
  late Timer _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final timeStr = DateFormat('HH:mm:ss').format(_now);
    final dateStr = DateFormat('EEE, dd MMM yyyy').format(_now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          timeStr,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
            color: JarvisColors.textPrimary,
          ),
        ),
        Text(
          dateStr,
          style: const TextStyle(
            fontSize: 12,
            color: JarvisColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _ContinuousMicCard extends StatelessWidget {
  const _ContinuousMicCard({
    required this.voiceState,
    required this.lowRamMode,
    required this.onToggle,
  });

  final ContinuousVoiceState voiceState;
  final bool lowRamMode;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final active = voiceState.isListening;
    final color = active ? JarvisColors.online : JarvisColors.warning;

    return JarvisCard(
      enableGlow: active && !lowRamMode,
      borderColor: color.withValues(alpha: 0.55),
      onTap: onToggle,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.16),
              border: Border.all(color: color),
            ),
            child: Icon(
              active ? Icons.mic : Icons.mic_off,
              color: color,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active ? 'MIC AKTIF (HANDS-FREE)' : 'MIC DIJEDA',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  voiceState.lastHeard.isNotEmpty
                      ? '"${voiceState.lastHeard}"'
                      : voiceState.statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: JarvisColors.textPrimary,
                  ),
                ),
                const Text(
                  'Bilang "jangan mendengar dulu" untuk jeda mic',
                  style: TextStyle(
                    fontSize: 11,
                    color: JarvisColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            active ? Icons.pause_circle_outline : Icons.play_circle_outline,
            color: color,
          ),
        ],
      ),
    );
  }
}

class _WeatherAndAiLimitRow extends StatelessWidget {
  const _WeatherAndAiLimitRow({
    required this.weather,
    required this.aiUsage,
    required this.isOnline,
  });

  final WeatherInfo? weather;
  final AiUsageInfo? aiUsage;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: JarvisCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.wb_sunny_outlined,
                        color: JarvisColors.cyan, size: 18),
                    SizedBox(width: 6),
                    Text(
                      'CUACA',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: JarvisColors.cyan,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (weather == null)
                  Text(
                    isOnline ? 'Memuat / tidak tersedia' : 'Offline',
                    style: const TextStyle(
                      fontSize: 12,
                      color: JarvisColors.textSecondary,
                    ),
                  )
                else ...[
                  Text(
                    '${weather!.temperatureC.toStringAsFixed(1)}°C',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: JarvisColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${weather!.city} • ${weather!.condition}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: JarvisColors.textSecondary,
                    ),
                  ),
                  Text(
                    'RH ${weather!.humidity}% • ${weather!.windKmh.toStringAsFixed(0)} km/j',
                    style: const TextStyle(
                      fontSize: 11,
                      color: JarvisColors.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: JarvisCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.speed, color: JarvisColors.cyan, size: 18),
                    SizedBox(width: 6),
                    Text(
                      'LIMIT AI',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: JarvisColors.cyan,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (aiUsage == null)
                  const Text(
                    'Backend offline / belum diset',
                    style: TextStyle(
                      fontSize: 12,
                      color: JarvisColors.textSecondary,
                    ),
                  )
                else ...[
                  Text(
                    '${aiUsage!.requestsToday} req/hari',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: JarvisColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${aiUsage!.requestsLastMinute}/mnt • ${aiUsage!.lastStatus}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: aiUsage!.lastStatus.contains('429')
                          ? JarvisColors.offline
                          : JarvisColors.online,
                    ),
                  ),
                  Text(
                    aiUsage!.model,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: JarvisColors.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PcNotificationsCard extends StatelessWidget {
  const _PcNotificationsCard({
    required this.notifications,
    required this.pcName,
    required this.onOpenPc,
  });

  final List<PcNotificationItem> notifications;
  final String pcName;
  final VoidCallback onOpenPc;

  @override
  Widget build(BuildContext context) {
    return JarvisCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'NOTIFIKASI PC ($pcName)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: JarvisColors.cyan,
                ),
              ),
              TextButton(
                onPressed: onOpenPc,
                child: const Text('Buka PC'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (notifications.isEmpty)
            const Text(
              'Belum ada notifikasi dari PC Agent (PC belum terhubung atau belum dikonfigurasi).',
              style: TextStyle(fontSize: 12, color: JarvisColors.textSecondary),
            )
          else
            ...notifications.map((n) {
              final color = switch (n.level) {
                'error' => JarvisColors.offline,
                'warning' => JarvisColors.warning,
                _ => JarvisColors.online,
              };
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.notifications_active_outlined,
                        color: color, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            n.title,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: JarvisColors.textPrimary,
                            ),
                          ),
                          Text(
                            n.message,
                            style: const TextStyle(
                              fontSize: 12,
                              color: JarvisColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.networkLabel});

  final String networkLabel;

  @override
  Widget build(BuildContext context) {
    return JarvisCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      borderColor: JarvisColors.warning.withValues(alpha: 0.6),
      child: Row(
        children: [
          const Icon(Icons.cloud_off, color: JarvisColors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Offline Mode ($networkLabel). Local dashboard, logs, and settings remain available.',
              style: const TextStyle(
                fontSize: 12,
                color: JarvisColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusGrid extends StatelessWidget {
  const _StatusGrid({
    required this.dashboard,
    required this.pcName,
    required this.lowRamMode,
    required this.onNavigateTab,
  });

  final SystemDashboardState dashboard;
  final String pcName;
  final bool lowRamMode;
  final ValueChanged<int> onNavigateTab;

  @override
  Widget build(BuildContext context) {
    final items = [
      _StatusItem(
        title: 'AI Engine',
        subtitle: 'DIAN Backend',
        icon: Icons.psychology_outlined,
        health: dashboard.aiBackendHealth,
        onTap: () => onNavigateTab(1),
      ),
      _StatusItem(
        title: 'Network',
        subtitle: dashboard.networkLabel,
        icon: Icons.wifi,
        health: dashboard.isNetworkOnline
            ? ConnectionHealth.online
            : ConnectionHealth.offline,
        onTap: () => onNavigateTab(5),
      ),
      _StatusItem(
        title: 'Home Assistant',
        subtitle: 'Smart Home Hub',
        icon: Icons.home_outlined,
        health: dashboard.homeAssistantHealth,
        onTap: () => onNavigateTab(2),
      ),
      _StatusItem(
        title: pcName,
        subtitle: 'PC Control & WoL',
        icon: Icons.computer_outlined,
        health: dashboard.pcHealth,
        onTap: () => onNavigateTab(3),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 760 ? 4 : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.35,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            return JarvisCard(
              onTap: item.onTap,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(item.icon, color: JarvisColors.cyan, size: 22),
                      const SizedBox(width: 6),
                      Flexible(child: StatusBadge(health: item.health)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: JarvisColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: JarvisColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _StatusItem {
  const _StatusItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.health,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final ConnectionHealth health;
  final VoidCallback onTap;
}

class _RecentActivityCard extends StatelessWidget {
  const _RecentActivityCard({
    required this.logs,
    required this.onOpenSettings,
  });

  final List<ActivityLogEntry> logs;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return JarvisCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'RECENT ACTIVITY',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: JarvisColors.cyan,
                ),
              ),
              TextButton(
                onPressed: onOpenSettings,
                child: const Text('Configure'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (logs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No local activity recorded yet. Configure endpoints in Settings or refresh status.',
                style: TextStyle(
                  fontSize: 13,
                  color: JarvisColors.textSecondary,
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: logs.length,
              separatorBuilder: (_, _) =>
                  const Divider(color: JarvisColors.border, height: 16),
              itemBuilder: (context, index) {
                final log = logs[index];
                final time = DateFormat('HH:mm:ss').format(log.createdAt);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      time,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFeatures: [FontFeature.tabularFigures()],
                        color: JarvisColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '[${log.source}] ${log.action}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: JarvisColors.textPrimary,
                            ),
                          ),
                          if (log.detail != null && log.detail!.isNotEmpty)
                            Text(
                              log.detail!,
                              style: const TextStyle(
                                fontSize: 11,
                                color: JarvisColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      log.status,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: JarvisColors.cyan,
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
