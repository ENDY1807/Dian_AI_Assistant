import 'package:flutter/material.dart';
import 'core/api_client.dart';
import 'features/call_screen.dart';
import 'features/chat_screen.dart';
import 'features/command_center_screens.dart';
import 'features/dashboard_screen.dart';
import 'features/memory_screen.dart';
import 'features/smart_home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const baseUrl = String.fromEnvironment('DIAN_CORE_URL', defaultValue: 'http://10.0.2.2:8000');
  runApp(DianCompanionApp(apiClient: DianApiClient(baseUrl: baseUrl)));
}

class DianCompanionApp extends StatelessWidget {
  const DianCompanionApp({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  Widget build(BuildContext context) {
    const bgGraphite = Color(0xFF0E0F12);
    const panelGraphite = Color(0xFF15171C);
    const surfaceRaised = Color(0xFF1C1F26);
    const textPrimary = Color(0xFFEDEDEF);
    const accentCyan = Color(0xFF38BDF8);

    return MaterialApp(
      title: 'Dian AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: bgGraphite,
        colorScheme: const ColorScheme.dark(
          primary: textPrimary,
          onPrimary: bgGraphite,
          secondary: accentCyan,
          surface: panelGraphite,
          onSurface: textPrimary,
          surfaceContainerHighest: surfaceRaised,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF111318),
          foregroundColor: textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleTextStyle: TextStyle(
            color: textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        drawerTheme: const DrawerThemeData(
          backgroundColor: Color(0xFF111318),
        ),
        cardTheme: CardThemeData(
          color: panelGraphite,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: textPrimary,
            foregroundColor: bgGraphite,
            textStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: textPrimary,
            side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
            textStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ),
      home: DianShell(apiClient: apiClient),
    );
  }
}

class DianShell extends StatefulWidget {
  const DianShell({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<DianShell> createState() => _DianShellState();
}

class _DianShellState extends State<DianShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final navItems = <(IconData, String, Widget)>[
      (Icons.dashboard_outlined, 'Dashboard', DashboardScreen(apiClient: widget.apiClient)),
      (Icons.chat_bubble_outline, 'AI Chat', ChatScreen(apiClient: widget.apiClient)),
      (Icons.mic_none, 'Voice Assistant', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'voice')),
      (Icons.psychology_outlined, 'Memory Center', MemoryScreen(apiClient: widget.apiClient)),
      (Icons.smart_toy_outlined, 'Agent Management', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'agents')),
      (Icons.bolt_outlined, 'Automation Center', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'tasks')),
      (Icons.notifications_none, 'Notification Center', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'notifications')),
      (Icons.monitor_outlined, 'PC Control', DashboardScreen(apiClient: widget.apiClient)),
      (Icons.devices_outlined, 'Device Management', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'devices')),
      (Icons.home_outlined, 'Smart Home', SmartHomeScreen(apiClient: widget.apiClient)),
      (Icons.public_outlined, 'Research History', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'research')),
      (Icons.check_box_outlined, 'Task Manager', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'tasks')),
      (Icons.history, 'Activity Logs', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'logs')),
      (Icons.tune, 'Model Settings', CommandCenterMoreScreen(apiClient: widget.apiClient, initialSection: 'models')),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(navItems[_index].$2),
        actions: [
          IconButton(
            icon: const Icon(Icons.desktop_windows_outlined, size: 20),
            tooltip: 'Pindah System ke PC',
            onPressed: () async {
              await widget.apiClient.runPcAction('handoff_to_pc', navItems[_index].$2);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('System dipindahkan ke PC.')),
                );
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.call_outlined, size: 20),
            tooltip: 'Real-time AI Call',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => CallScreen(apiClient: widget.apiClient)),
              );
            },
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF34D399),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Dian AI',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: navItems.length,
                  itemBuilder: (context, i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    child: ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      selected: _index == i,
                      selectedTileColor: const Color(0xFF1C1F26),
                      leading: Icon(
                        navItems[i].$1,
                        size: 18,
                        color: _index == i ? const Color(0xFFEDEDEF) : const Color(0xFFA1A1AA),
                      ),
                      title: Text(
                        navItems[i].$2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _index == i ? FontWeight.w500 : FontWeight.w400,
                          color: _index == i ? const Color(0xFFEDEDEF) : const Color(0xFFA1A1AA),
                        ),
                      ),
                      onTap: () {
                        setState(() => _index = i);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: navItems[_index].$3,
    );
  }
}
