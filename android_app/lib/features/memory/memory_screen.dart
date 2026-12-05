import 'package:flutter/material.dart';

import '../../core/widgets/jarvis_widgets.dart';

class MemoryScreen extends StatelessWidget {
  const MemoryScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return ModulePhaseNotice(
      icon: Icons.memory_outlined,
      title: 'Personal Memory System',
      phaseLabel: 'PHASE 4 • LONG-TERM MEMORY',
      description:
          'Local SQLite memory tables are initialized and ready. Full CRUD, category filtering, and AI context retrieval will be enabled in Phase 4. Passwords and API tokens are strictly isolated in Android Keystore.',
      actionLabel: 'View Security Settings',
      onAction: onOpenSettings,
    );
  }
}
