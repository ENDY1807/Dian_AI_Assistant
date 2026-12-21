import 'package:flutter/material.dart';
import 'core/api_client.dart';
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
    const bgObsidian = Color(0xFF070B12);
    const panelDark = Color(0xFF0F1726);
    const accentCyan = Color(0xFF38BDF8);

    return MaterialApp(
      title: 'Dian AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: bgObsidian,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accentCyan,
          brightness: Brightness.dark,
          surface: panelDark,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF090E18),
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: panelDark.withValues(alpha: 0.85),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: const Color(0xFF94A3B8).withValues(alpha: 0.16)),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xFF090E18),
          indicatorColor: Color(0x2638BDF8),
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
    final pages = [
      DashboardScreen(apiClient: widget.apiClient),
      ChatScreen(apiClient: widget.apiClient),
      MemoryScreen(apiClient: widget.apiClient),
      SmartHomeScreen(apiClient: widget.apiClient),
      CommandCenterMoreScreen(apiClient: widget.apiClient),
    ];

    final titles = ['Dian AI', 'AI Chat', 'Memory Center', 'Smart Home', 'Command Center'];

    return Scaffold(
      appBar: AppBar(title: Text(titles[_index])),
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Status'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined), label: 'Memory'),
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.grid_view_outlined), label: 'More'),
        ],
      ),
    );
  }
}
