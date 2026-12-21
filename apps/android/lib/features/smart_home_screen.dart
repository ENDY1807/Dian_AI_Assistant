import 'package:flutter/material.dart';
import '../core/api_client.dart';

class SmartHomeScreen extends StatefulWidget {
  const SmartHomeScreen({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<SmartHomeScreen> createState() => _SmartHomeScreenState();
}

class _SmartHomeScreenState extends State<SmartHomeScreen> {
  List<dynamic> _devices = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.apiClient.fetchSmartHomeDevices();
      setState(() {
        _devices = data;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Home'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : _devices.isEmpty
                  ? const Center(child: Text('No Home Assistant devices synced yet.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _devices.length,
                      itemBuilder: (context, idx) {
                        final dev = _devices[idx];
                        return Card(
                          child: ListTile(
                            title: Text(dev['friendly_name'] ?? ''),
                            subtitle: Text('${dev['ha_entity_id']} • ${dev['state']}'),
                          ),
                        );
                      },
                    ),
    );
  }
}
