import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/local_database.dart';
import '../../core/network/connectivity_service.dart';
import '../../core/theme/jarvis_theme.dart';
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
          const SizedBox(height: 16),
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
                _StatusGrid(
                  dashboard: dashboard,
                  pcName: pcName,
                  lowRamMode: lowRamMode,
                  onNavigateTab: onNavigateTab,
                ),
                const SizedBox(height: 16),
                _VoiceQuickAction(
                  lowRamMode: lowRamMode,
                  onPressed: () async {
                    final db = ref.read(localDatabaseProvider);
                    await db.addActivityLog(
                      source: 'Voice',
                      action: 'Push-to-Talk triggered',
                      status: 'PHASE 3',
                      detail: 'Navigating to Assistant module',
                    );
                    await ref.read(homeStatusProvider.notifier).refresh();
                    onNavigateTab(1);
                  },
                ),
                const SizedBox(height: 16),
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

class _VoiceQuickAction extends StatelessWidget {
  const _VoiceQuickAction({
    required this.lowRamMode,
    required this.onPressed,
  });

  final bool lowRamMode;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return JarvisCard(
      enableGlow: !lowRamMode,
      borderColor: JarvisColors.cyan.withValues(alpha: 0.4),
      onTap: onPressed,
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: JarvisColors.cyan.withValues(alpha: 0.16),
              border: Border.all(color: JarvisColors.cyan),
            ),
            child: const Icon(Icons.mic_none, color: JarvisColors.cyan),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Voice Assistant (Push-to-Talk)',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: JarvisColors.textPrimary,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Push-to-Talk (Male 20s • ID) • "Hey Dian" in Phase 3',
                  style: TextStyle(
                    fontSize: 12,
                    color: JarvisColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: JarvisColors.cyan),
        ],
      ),
    );
  }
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
