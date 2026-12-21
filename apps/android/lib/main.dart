import 'package:flutter/material.dart';
import 'core/api_client.dart';
import 'features/chat_screen.dart';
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
    return MaterialApp(
      title: 'Dian AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00E5FF),
          brightness: Brightness.dark,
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
    ];

    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Status'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined), label: 'Memory'),
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
        ],
      ),
    );
  }
}
