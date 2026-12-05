import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/jarvis_widgets.dart';
import '../settings/settings_provider.dart';

class SmartHomeScreen extends ConsumerWidget {
  const SmartHomeScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value;
    final configured =
        settings != null && settings.homeAssistantUrl.isNotEmpty;

    return ModulePhaseNotice(
      icon: Icons.home_outlined,
      title: 'Smart Home Controller',
      phaseLabel: 'PHASE 5 • HOME ASSISTANT',
      description: configured
          ? 'Home Assistant (${settings.homeAssistantUrl}) is configured. Real device discovery (lamps, fans, speakers) and automations will be enabled in Phase 5.'
          : 'Home Assistant is not configured yet. Add your Home Assistant URL and Long-Lived Token in Settings.',
      actionLabel: 'Configure Home Assistant',
      onAction: onOpenSettings,
    );
  }
}
