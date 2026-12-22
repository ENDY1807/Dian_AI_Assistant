import 'dart:async';
import 'package:flutter/material.dart';
import '../core/api_client.dart';
import 'call_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic>? _status;
  Map<String, dynamic>? _pcMetrics;
  Map<String, dynamic>? _usage;
  Map<String, dynamic>? _incomingCall;
  List<dynamic> _approvals = [];
  final TextEditingController _macController = TextEditingController();
  String? _error;
  bool _loading = true;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _loadSavedPrefs();
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollLive());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _macController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedPrefs() async {
    final saved = await widget.apiClient.getPcMac();
    if (mounted && saved != null) {
      _macController.text = saved;
    }
  }

  Future<void> _pollLive() async {
    try {
      final pc = await widget.apiClient.fetchPcMetrics();
      final call = await widget.apiClient.fetchIncomingCall();
      if (!mounted) return;
      setState(() {
        _pcMetrics = pc;
        _incomingCall = call;
        if (_macController.text.isEmpty && pc['mac_address'] != null) {
          _macController.text = pc['mac_address'].toString();
        }
      });
    } catch (_) {}
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.apiClient.fetchSystemStatus(),
        widget.apiClient.fetchPcMetrics(),
        widget.apiClient.fetchModelUsage(),
        widget.apiClient.fetchPendingApprovals(),
        widget.apiClient.fetchIncomingCall(),
      ]);
      if (!mounted) return;
      final pc = results[1] as Map<String, dynamic>;
      setState(() {
        _status = results[0] as Map<String, dynamic>;
        _pcMetrics = pc;
        _usage = results[2] as Map<String, dynamic>;
        _approvals = results[3] as List<dynamic>;
        _incomingCall = results[4] as Map<String, dynamic>?;
        if (_macController.text.isEmpty && pc['mac_address'] != null) {
          _macController.text = pc['mac_address'].toString();
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _confirmPower(String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Confirm PC ${action.toUpperCase()}'),
        content: Text('Are you sure you want to $action your Windows host?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.apiClient.sendPcPower(action);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PC $action scheduled.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('WoL error: $e')));
      }
    }
  }

  Future<void> _respondCall(String action) async {
    if (_incomingCall == null) return;
    final msg = _incomingCall!['message']?.toString();
    try {
      await widget.apiClient.respondToCall(_incomingCall!['id'] as String, action);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _incomingCall = null;
    });
    if (action == 'answer') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CallScreen(
            apiClient: widget.apiClient,
            initialMessage: msg ?? 'Ada informasi penting untuk Anda.',
          ),
        ),
      );
    }
  }

  Widget _metricCard(String title, String value, String sub, double pct) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 12)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            Text(sub, style: const TextStyle(color: Color(0xFF71717A), fontSize: 11)),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (pct / 100).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: const Color(0xFF1C1F26),
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF38BDF8)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = (_usage?['summary'] as Map<String, dynamic>?) ?? {};
    final totalTokens = (summary['total_prompt_tokens'] ?? 0) + (summary['total_completion_tokens'] ?? 0);
    final isEmergency = _status?['emergency_stop'] == true;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Waiting for PC Core telemetry',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                            const SizedBox(height: 8),
                            Text(_error!, style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 12)),
                            const SizedBox(height: 16),
                            OutlinedButton(onPressed: _refresh, child: const Text('Retry')),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_incomingCall != null) ...[
                      Card(
                        color: const Color(0xFF0C2A3E),
                        child: ListTile(
                          leading: const Icon(Icons.phone_in_talk, color: Color(0xFF38BDF8)),
                          title: Text(
                            _incomingCall!['status'] == 'ringing'
                                ? 'Dian AI memanggil (Info Penting)...'
                                : 'Dalam Panggilan — Dian AI Berbicara',
                          ),
                          subtitle: Text(
                            _incomingCall!['status'] == 'ringing'
                                ? 'Angkat panggilan untuk mendengar pesan penting.'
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
                          isEmergency ? Icons.warning_amber : Icons.shield_outlined,
                          color: isEmergency ? Colors.redAccent : const Color(0xFF38BDF8),
                        ),
                        title: Text('Core: ${_status?['status'] ?? 'unknown'}'),
                        subtitle: Text(
                          'Agents: ${_status?['enabled_agents']}/${_status?['total_agents']}  •  AI Req: ${summary['total_requests'] ?? 0} ($totalTokens tok)',
                        ),
                        trailing: OutlinedButton(
                          onPressed: () async {
                            await widget.apiClient.toggleEmergencyStop(!isEmergency);
                            await _refresh();
                          },
                          child: Text(isEmergency ? 'Clear' : 'E-Stop'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _metricCard(
                            'PC CPU',
                            '${_pcMetrics?['cpu_percent'] ?? 0}%',
                            '${_pcMetrics?['cpu_cores_logical'] ?? 0} cores',
                            (_pcMetrics?['cpu_percent'] as num?)?.toDouble() ?? 0,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _metricCard(
                            'PC RAM',
                            '${_pcMetrics?['ram_percent'] ?? 0}%',
                            '${_pcMetrics?['ram_used_gb'] ?? 0}/${_pcMetrics?['ram_total_gb'] ?? 0} GB',
                            (_pcMetrics?['ram_percent'] as num?)?.toDouble() ?? 0,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _metricCard(
                      'Disk C: (${_pcMetrics?['hostname'] ?? '-'})',
                      '${_pcMetrics?['disk_percent'] ?? 0}%',
                      '${_pcMetrics?['disk_used_gb'] ?? 0}/${_pcMetrics?['disk_total_gb'] ?? 0} GB • ${_pcMetrics?['process_count'] ?? 0} processes',
                      (_pcMetrics?['disk_percent'] as num?)?.toDouble() ?? 0,
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('PC Power & Wake-on-LAN', style: TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: _wakePc,
                                  icon: const Icon(Icons.power_settings_new, size: 16),
                                  label: const Text('ON (WoL)'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _confirmPower('sleep'),
                                  icon: const Icon(Icons.bedtime_outlined, size: 16),
                                  label: const Text('Sleep'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _confirmPower('restart'),
                                  icon: const Icon(Icons.restart_alt, size: 16),
                                  label: const Text('Restart'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _confirmPower('shutdown'),
                                  icon: const Icon(Icons.power_settings_new, size: 16, color: Colors.redAccent),
                                  label: const Text('Shutdown', style: TextStyle(color: Colors.redAccent)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _macController,
                              decoration: const InputDecoration(
                                labelText: 'Target PC MAC Address',
                                hintText: 'AA:BB:CC:DD:EE:FF',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => widget.apiClient.runPcAction('launch_app', 'chrome'),
                                  icon: const Icon(Icons.open_in_browser, size: 16),
                                  label: const Text('Chrome'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => widget.apiClient.runPcAction('play_youtube', 'lofi hip hop'),
                                  icon: const Icon(Icons.play_circle_outline, size: 16),
                                  label: const Text('YouTube'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => widget.apiClient.runPcAction('play_music', ''),
                                  icon: const Icon(Icons.music_note, size: 16),
                                  label: const Text('Play Music'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => widget.apiClient.runPcAction('handoff_to_pc', 'dashboard'),
                                  icon: const Icon(Icons.desktop_windows_outlined, size: 16),
                                  label: const Text('Pindah ke PC'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_approvals.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text('Pending Approvals (${_approvals.length})',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      ..._approvals.map((a) => Card(
                            child: ListTile(
                              title: Text('${a['agent_slug']} • ${a['action']}'),
                              subtitle: Text('Scope: ${a['scope']} (${a['risk_level']})'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.close, color: Colors.redAccent),
                                    onPressed: () async {
                                      await widget.apiClient.decideApproval(a['id'], 'rejected');
                                      await _refresh();
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.check, color: Colors.greenAccent),
                                    onPressed: () async {
                                      await widget.apiClient.decideApproval(a['id'], 'approved');
                                      await _refresh();
                                    },
                                  ),
                                ],
                              ),
                            ),
                          )),
                    ],
                  ],
                ),
    );
  }
}
