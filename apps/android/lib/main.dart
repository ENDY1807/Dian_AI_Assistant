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
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: const Color(0xFF111318),
          indicatorColor: surfaceRaised,
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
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
          NavigationDestination(icon: Icon(Icons.dashboard_outlined, size: 20), label: 'Status'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline, size: 20), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined, size: 20), label: 'Memory'),
          NavigationDestination(icon: Icon(Icons.home_outlined, size: 20), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.grid_view_outlined, size: 20), label: 'More'),
        ],
      ),
    );
  }
}
