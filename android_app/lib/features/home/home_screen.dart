import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/network/connectivity_service.dart';
import '../../core/theme/jarvis_theme.dart';
import '../../core/widgets/jarvis_widgets.dart';
import '../pc_control/pc_control_provider.dart';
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
    final pcAsync = ref.watch(pcControlProvider);
    final lowRamMode = settingsAsync.value?.lowRamMode ?? true;
    final pcName = settingsAsync.value?.pcName ?? 'Dell OptiPlex 3080';

    return RefreshIndicator(
      color: JarvisColors.cyan,
      onRefresh: () async {
        await Future.wait([
          ref.read(homeStatusProvider.notifier).refresh(),
          ref.read(pcControlProvider.notifier).refresh(),
        ]);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          _ClockHeader(
            onRefresh: () {
              ref.read(homeStatusProvider.notifier).refresh();
              ref.read(pcControlProvider.notifier).refresh();
            },
          ),
          const SizedBox(height: 14),
          statusAsync.when(
            loading: () => const JarvisCard(
              padding: EdgeInsets.all(24),
              child: Center(
                child: CircularProgressIndicator(color: JarvisColors.cyan),
              ),
            ),
            error: (err, _) => JarvisCard(
              borderColor: JarvisColors.offline,
              child: Text(
                'Gagal memuat status: $err',
                style: const TextStyle(color: JarvisColors.textPrimary),
              ),
            ),
            data: (dashboard) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!dashboard.isNetworkOnline) ...[
                  _OfflineBanner(networkLabel: dashboard.networkLabel),
                  const SizedBox(height: 12),
                ],
                _WeatherAndSemiCircleLimitRow(
                  weather: dashboard.weather,
                  aiUsage: dashboard.aiUsage,
                  isOnline: dashboard.isNetworkOnline,
                  lowRamMode: lowRamMode,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          pcAsync.when(
            loading: () => const JarvisCard(
              padding: EdgeInsets.all(24),
              child: Center(
                child: CircularProgressIndicator(color: JarvisColors.cyan),
              ),
            ),
            error: (err, _) => JarvisCard(
              borderColor: JarvisColors.offline,
              child: Text('Gagal memuat PC: $err'),
            ),
            data: (pc) => _PcCircularTelemetryCard(
              pc: pc,
              pcName: pcName,
              lowRamMode: lowRamMode,
              onTap: () => onNavigateTab(3),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClockHeader extends StatelessWidget {
  const _ClockHeader({required this.onRefresh});

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return JarvisCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      borderColor: JarvisColors.cyan.withValues(alpha: 0.35),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const _LiveClockWidget(),
          IconButton(
            tooltip: 'Refresh',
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
    final dateStr = DateFormat('EEEE, dd MMM yyyy').format(_now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          timeStr,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
            color: JarvisColors.cyan,
            letterSpacing: 1.2,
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
              'Offline ($networkLabel). Data lokal tetap tersedia.',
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

class _WeatherAndSemiCircleLimitRow extends StatelessWidget {
  const _WeatherAndSemiCircleLimitRow({
    required this.weather,
    required this.aiUsage,
    required this.isOnline,
    required this.lowRamMode,
  });

  final WeatherInfo? weather;
  final AiUsageInfo? aiUsage;
  final bool isOnline;
  final bool lowRamMode;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 174,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: JarvisCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                  const SizedBox(height: 10),
                  if (weather == null)
                    Text(
                      isOnline ? 'Memuat...' : 'Offline',
                      style: const TextStyle(
                        fontSize: 13,
                        color: JarvisColors.textSecondary,
                      ),
                    )
                  else ...[
                    Text(
                      '${weather!.temperatureC.toStringAsFixed(1)}°C',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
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
            child: _SemiCircleAiLimitCard(
              aiUsage: aiUsage,
              enableGlow: !lowRamMode,
            ),
          ),
        ],
      ),
    );
  }
}

class _SemiCircleAiLimitCard extends StatelessWidget {
  const _SemiCircleAiLimitCard({
    required this.aiUsage,
    required this.enableGlow,
  });

  final AiUsageInfo? aiUsage;
  final bool enableGlow;

  static const int _dailyVisualScale = 250;

  @override
  Widget build(BuildContext context) {
    final reqToday = aiUsage?.requestsToday ?? 0;
    final progress = (reqToday / _dailyVisualScale).clamp(0.0, 1.0);
    final isLimited = aiUsage?.lastStatus.contains('429') ?? false;
    final arcColor = isLimited ? JarvisColors.offline : JarvisColors.cyan;

    return JarvisCard(
      enableGlow: enableGlow,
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
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: 118,
              height: 68,
              child: CustomPaint(
                painter: _SemiCircleGaugePainter(
                  progress: aiUsage == null ? 0 : progress,
                  arcColor: arcColor,
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      aiUsage == null ? '-' : '$reqToday req',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              aiUsage == null
                  ? 'Backend offline'
                  : '${aiUsage!.requestsLastMinute}/mnt • ${aiUsage!.lastStatus}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isLimited ? JarvisColors.offline : JarvisColors.online,
              ),
            ),
          ),
          if (aiUsage != null) ...[
            const SizedBox(height: 2),
            Center(
              child: _AiResetCountdownText(
                dailyResetInSeconds: aiUsage!.dailyResetInSeconds,
                minuteResetInSeconds: aiUsage!.minuteResetInSeconds,
                isLimited: isLimited,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AiResetCountdownText extends StatefulWidget {
  const _AiResetCountdownText({
    required this.dailyResetInSeconds,
    required this.minuteResetInSeconds,
    required this.isLimited,
  });

  final int? dailyResetInSeconds;
  final int minuteResetInSeconds;
  final bool isLimited;

  @override
  State<_AiResetCountdownText> createState() => _AiResetCountdownTextState();
}

class _AiResetCountdownTextState extends State<_AiResetCountdownText> {
  late int? _dailyLeft;
  late int _minuteLeft;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncFromWidget();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_dailyLeft != null && _dailyLeft! > 0) _dailyLeft = _dailyLeft! - 1;
        if (_minuteLeft > 0) _minuteLeft -= 1;
      });
    });
  }

  @override
  void didUpdateWidget(covariant _AiResetCountdownText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dailyResetInSeconds != widget.dailyResetInSeconds ||
        oldWidget.minuteResetInSeconds != widget.minuteResetInSeconds) {
      _syncFromWidget();
    }
  }

  void _syncFromWidget() {
    _dailyLeft = widget.dailyResetInSeconds;
    _minuteLeft = widget.minuteResetInSeconds;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatDuration(int totalSeconds) {
    final h = totalSeconds ~/ 3600;
    final m = (totalSeconds % 3600) ~/ 60;
    final s = totalSeconds % 60;
    if (h > 0) return '${h}j ${m}m';
    if (m > 0) return '${m}m ${s}d';
    return '${s}d';
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.isLimited && _minuteLeft > 0
        ? 'Reset mnt: ${_minuteLeft}d'
        : (_dailyLeft != null
            ? 'Reset: ${_formatDuration(_dailyLeft!)}'
            : '');
    if (text.isEmpty) return const SizedBox.shrink();

    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 10,
        fontFeatures: [FontFeature.tabularFigures()],
        color: JarvisColors.textSecondary,
      ),
    );
  }
}

class _SemiCircleGaugePainter extends CustomPainter {
  const _SemiCircleGaugePainter({
    required this.progress,
    required this.arcColor,
  });

  final double progress;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 10.0;
    final rect = Rect.fromLTWH(
      strokeWidth / 2,
      strokeWidth / 2,
      size.width - strokeWidth,
      (size.height - strokeWidth / 2) * 2,
    );

    final trackPaint = Paint()
      ..color = JarvisColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final valuePaint = Paint()
      ..color = arcColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, math.pi, math.pi, false, trackPaint);
    if (progress > 0) {
      canvas.drawArc(rect, math.pi, math.pi * progress, false, valuePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SemiCircleGaugePainter old) =>
      old.progress != progress || old.arcColor != arcColor;
}

class _PcCircularTelemetryCard extends StatelessWidget {
  const _PcCircularTelemetryCard({
    required this.pc,
    required this.pcName,
    required this.lowRamMode,
    required this.onTap,
  });

  final PcStatusState pc;
  final String pcName;
  final bool lowRamMode;
  final VoidCallback onTap;

  String _formatUptime(int? seconds) {
    if (seconds == null) return '-';
    final d = Duration(seconds: seconds);
    return '${d.inHours}j ${d.inMinutes % 60}m';
  }

  @override
  Widget build(BuildContext context) {
    return JarvisCard(
      onTap: onTap,
      enableGlow: pc.online && !lowRamMode,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.computer, color: JarvisColors.cyan, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pcName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: JarvisColors.textPrimary,
                      ),
                    ),
                    Text(
                      pc.online
                          ? 'Uptime ${_formatUptime(pc.uptimeSeconds)}'
                          : (pc.statusMessage ?? 'PC Offline'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _CircleGauge(
                label: 'CPU',
                percent: pc.cpuPercent,
                sublabel: pc.cpuPercent != null
                    ? '${pc.cpuPercent!.toStringAsFixed(0)}%'
                    : '-',
              ),
              _CircleGauge(
                label: 'RAM',
                percent: pc.ramPercent,
                sublabel: pc.ramUsedGb != null
                    ? '${pc.ramUsedGb}/${pc.ramTotalGb}G'
                    : '-',
              ),
              _CircleGauge(
                label: 'DISK',
                percent: pc.diskPercent,
                sublabel: pc.diskFreeGb != null
                    ? '${pc.diskFreeGb!.toStringAsFixed(0)}G free'
                    : '-',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CircleGauge extends StatelessWidget {
  const _CircleGauge({
    required this.label,
    required this.percent,
    required this.sublabel,
  });

  final String label;
  final double? percent;
  final String sublabel;

  @override
  Widget build(BuildContext context) {
    final pct = (percent ?? 0).clamp(0.0, 100.0);
    final color = pct >= 85
        ? JarvisColors.offline
        : (pct >= 65 ? JarvisColors.warning : JarvisColors.cyan);

    return Column(
      children: [
        SizedBox(
          width: 72,
          height: 72,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: percent == null ? 0 : pct / 100.0,
                strokeWidth: 7,
                backgroundColor: JarvisColors.border,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
              Center(
                child: Text(
                  percent == null ? '-' : '${pct.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                    color: JarvisColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: JarvisColors.cyan,
          ),
        ),
        Text(
          sublabel,
          style: const TextStyle(
            fontSize: 10,
            color: JarvisColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
