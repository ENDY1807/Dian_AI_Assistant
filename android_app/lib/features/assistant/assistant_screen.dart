import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/jarvis_widgets.dart';
import '../settings/settings_provider.dart';

class AssistantScreen extends ConsumerWidget {
  const AssistantScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value;
    final configured = settings != null && settings.backendUrl.isNotEmpty;

    return ModulePhaseNotice(
      icon: Icons.psychology_outlined,
      title: 'DIAN AI Assistant',
      phaseLabel: 'PHASE 2 • AI ENGINE',
      description: configured
          ? 'Backend URL (${settings.backendUrl}) is configured. Conversational chat with DIAN (santainya gaya 20-an, Bahasa Indonesia), streaming responses, and tool calling will be activated in Phase 2.'
          : 'No DIAN Backend URL configured yet. Configure your FastAPI backend in Settings before Phase 2 chat integration.',
      actionLabel: 'Open Settings',
      onAction: onOpenSettings,
    );
  }
}
