import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/jarvis_theme.dart';
import '../core/voice/voice_service.dart';
import '../features/assistant/assistant_screen.dart';
import '../features/home/home_screen.dart';
import '../features/memory/memory_screen.dart';
import '../features/pc_control/pc_control_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/smart_home/smart_home_screen.dart';

class SelectedTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    if (index >= 0 && index <= 5 && state != index) {
      state = index;
    }
  }
}

final selectedTabProvider = NotifierProvider<SelectedTabNotifier, int>(
  SelectedTabNotifier.new,
);

/// Responsive 6-tab shell supporting phones (NavigationBar) and wider screens (NavigationRail).
class JarvisShell extends ConsumerStatefulWidget {
  const JarvisShell({super.key});

  @override
  ConsumerState<JarvisShell> createState() => _JarvisShellState();
}

class _JarvisShellState extends ConsumerState<JarvisShell> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(continuousVoiceProvider.notifier).startIfEnabled();
    });
  }

  void _goToTab(int index) {
    ref.read(selectedTabProvider.notifier).setTab(index);
  }

  static const _destinations = [
    (label: 'Home', icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard),
    (label: 'Assistant', icon: Icons.psychology_outlined, activeIcon: Icons.psychology),
    (label: 'Smart Home', icon: Icons.home_outlined, activeIcon: Icons.home),
    (label: 'PC Control', icon: Icons.computer_outlined, activeIcon: Icons.computer),
    (label: 'Memory', icon: Icons.memory_outlined, activeIcon: Icons.memory),
    (label: 'Settings', icon: Icons.settings_outlined, activeIcon: Icons.settings),
  ];

  @override
  Widget build(BuildContext context) {
    final selectedIndex = ref.watch(selectedTabProvider);

    final pages = [
      HomeScreen(onNavigateTab: _goToTab),
      AssistantScreen(onOpenSettings: () => _goToTab(5)),
      SmartHomeScreen(onOpenSettings: () => _goToTab(5)),
      PcControlScreen(onOpenSettings: () => _goToTab(5)),
      MemoryScreen(onOpenSettings: () => _goToTab(5)),
      const SettingsScreen(),
    ];

    final isWide = MediaQuery.sizeOf(context).width >= 640;

    return Scaffold(
      body: SafeArea(
        child: isWide
            ? Row(
                children: [
                  NavigationRail(
                    backgroundColor: JarvisColors.surface,
                    selectedIndex: selectedIndex,
                    onDestinationSelected: _goToTab,
                    labelType: NavigationRailLabelType.all,
                    selectedIconTheme:
                        const IconThemeData(color: JarvisColors.cyan),
                    selectedLabelTextStyle: const TextStyle(
                      color: JarvisColors.cyan,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                    unselectedLabelTextStyle: const TextStyle(
                      color: JarvisColors.textSecondary,
                      fontSize: 11,
                    ),
                    destinations: _destinations
                        .map(
                          (d) => NavigationRailDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.activeIcon),
                            label: Text(d.label),
                          ),
                        )
                        .toList(),
                  ),
                  const VerticalDivider(
                    width: 1,
                    color: JarvisColors.border,
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: selectedIndex,
                      children: pages,
                    ),
                  ),
                ],
              )
            : IndexedStack(
                index: selectedIndex,
                children: pages,
              ),
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: _goToTab,
              labelBehavior:
                  NavigationDestinationLabelBehavior.alwaysShow,
              destinations: _destinations
                  .map(
                    (d) => NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.activeIcon),
                      label: d.label,
                    ),
                  )
                  .toList(),
            ),
    );
  }
}
