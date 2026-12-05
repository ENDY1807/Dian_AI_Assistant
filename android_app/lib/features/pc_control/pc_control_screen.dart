import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/jarvis_widgets.dart';
import '../settings/settings_provider.dart';

class PcControlScreen extends ConsumerWidget {
  const PcControlScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value;
    final pcName = settings?.pcName ?? 'Dell OptiPlex 3080';
    final hasNetworkInfo =
        settings != null && (settings.pcIp.isNotEmpty || settings.pcMac.isNotEmpty);

    return ModulePhaseNotice(
      icon: Icons.computer_outlined,
      title: 'PC & Server Control',
      phaseLabel: 'PHASE 6 & 7 • PC AGENT',
      description: hasNetworkInfo
          ? 'Target: $pcName (IP: ${settings.pcIp.isEmpty ? "-" : settings.pcIp}, MAC: ${settings.pcMac.isEmpty ? "-" : settings.pcMac}). Wake-on-LAN, Windows 11 telemetry, and Pterodactyl/Minecraft server monitoring will be implemented in Phases 6–7.'
          : 'Target PC ($pcName) network details are not set. Configure IP, MAC address, and PC Agent token in Settings.',
      actionLabel: 'Configure Target PC',
      onAction: onOpenSettings,
    );
  }
}
