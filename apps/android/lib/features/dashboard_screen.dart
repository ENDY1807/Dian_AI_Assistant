import 'package:flutter/material.dart';
import '../core/api_client.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic>? _status;
  Map<String, dynamic>? _incomingCall;
  List<dynamic> _approvals = [];
  List<dynamic> _notifications = [];
  final TextEditingController _macController = TextEditingController();
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSavedMac();
    _refresh();
  }

  Future<void> _loadSavedMac() async {
    final saved = await widget.apiClient.getPcMac();
    if (saved != null && mounted) {
      _macController.text = saved;
    }
  }

  Future<void> _wakePc() async {
    final mac = _macController.text.trim();
    if (mac.isEmpty) return;
    await widget.apiClient.savePcMac(mac);
    try {
      await widget.apiClient.sendWakeOnLanLocal(mac);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('WoL magic packet sent to $mac')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('WoL error: $e')),
        );
      }
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await widget.apiClient.fetchSystemStatus();
      final approvals = await widget.apiClient.fetchPendingApprovals();
      final notifications = await widget.apiClient.fetchNotifications();
      final incomingCall = await widget.apiClient.fetchIncomingCall();
      setState(() {
        _status = status;
        _approvals = approvals;
        _notifications = notifications;
        _incomingCall = incomingCall;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _handleDecision(String id, String decision) async {
    await widget.apiClient.decideApproval(id, decision);
    await _refresh();
  }

  Future<void> _respondCall(String action) async {
    if (_incomingCall == null) return;
    final res = await widget.apiClient.respondToCall(_incomingCall!['id'] as String, action);
    setState(() {
      _incomingCall = action == 'answer' ? res : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DIAN AI Companion'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(_error!)))
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_incomingCall != null) ...[
                        Card(
                          color: Colors.cyan.withValues(alpha: 0.16),
                          child: ListTile(
                            leading: const Icon(Icons.phone_in_talk, color: Colors.cyanAccent),
                            title: Text(
                              _incomingCall!['status'] == 'ringing'
                                  ? 'DIAN AI memanggil (Info Penting)...'
                                  : 'DIAN AI Berbicara:',
                            ),
                            subtitle: Text(
                              _incomingCall!['status'] == 'ringing'
                                  ? 'Angkat panggilan untuk mendengar informasi penting.'
                                  : (_incomingCall!['message']?.toString() ?? ''),
                            ),
                            trailing: _incomingCall!['status'] == 'ringing'
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.call_end, color: Colors.redAccent),
                                        onPressed: () => _respondCall('decline'),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.call, color: Colors.greenAccent),
                                        onPressed: () => _respondCall('answer'),
                                      ),
                                    ],
                                  )
                                : IconButton(
                                    icon: const Icon(Icons.call_end, color: Colors.redAccent),
                                    onPressed: () => _respondCall('end'),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Card(
                        child: ListTile(
                          leading: Icon(
                            _status?['emergency_stop'] == true
                                ? Icons.warning_amber
                                : Icons.shield_outlined,
                            color: _status?['emergency_stop'] == true
                                ? Colors.redAccent
                                : Colors.cyanAccent,
                          ),
                          title: Text('Core: ${_status?['status'] ?? 'unknown'}'),
                          subtitle: Text(
                            'Agents: ${_status?['enabled_agents']}/${_status?['total_agents']}  •  Devices: ${_status?['connected_devices']}',
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Wake-on-LAN (PC Power On)',
                                  style: Theme.of(context).textTheme.titleSmall),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _macController,
                                      decoration: const InputDecoration(
                                        hintText: 'PC MAC (AA:BB:CC:DD:EE:FF)',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.icon(
                                    onPressed: _wakePc,
                                    icon: const Icon(Icons.power_settings_new),
                                    label: const Text('Wake PC'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('Pending Approvals (${_approvals.length})',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (_approvals.isEmpty)
                        const Text('No pending approvals.')
                      else
                        ..._approvals.map((a) => Card(
                              child: ListTile(
                                title: Text('${a['agent_slug']} • ${a['action']}'),
                                subtitle: Text('Scope: ${a['scope']} (${a['risk_level']})'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.close, color: Colors.redAccent),
                                      onPressed: () => _handleDecision(a['id'], 'rejected'),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.check, color: Colors.greenAccent),
                                      onPressed: () => _handleDecision(a['id'], 'approved'),
                                    ),
                                  ],
                                ),
                              ),
                            )),
                      const SizedBox(height: 16),
                      Text('Notifications (${_notifications.length})',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      ..._notifications.take(10).map((n) => Card(
                            child: ListTile(
                              title: Text(n['title'] ?? ''),
                              subtitle: Text(n['body'] ?? ''),
                              trailing: Text(n['category'] ?? ''),
                            ),
                          )),
                    ],
                  ),
                ),
    );
  }
}
