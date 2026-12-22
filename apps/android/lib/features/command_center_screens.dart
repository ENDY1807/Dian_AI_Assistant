import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../core/api_client.dart';

class CommandCenterMoreScreen extends StatefulWidget {
  const CommandCenterMoreScreen({
    super.key,
    required this.apiClient,
    this.initialSection = 'agents',
  });

  final DianApiClient apiClient;
  final String initialSection;

  @override
  State<CommandCenterMoreScreen> createState() => _CommandCenterMoreScreenState();
}

class _CommandCenterMoreScreenState extends State<CommandCenterMoreScreen> {
  late String _section;
  List<dynamic> _items = [];
  Map<String, dynamic>? _voiceState;
  Map<String, dynamic>? _usage;
  bool _loading = true;
  String? _error;
  final TextEditingController _inputCtrl = TextEditingController();
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _voiceListening = false;
  String _voiceResult = '';

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    _load();
  }

  @override
  void didUpdateWidget(covariant CommandCenterMoreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      setState(() => _section = widget.initialSection);
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      List<dynamic> items = [];
      Map<String, dynamic>? voice;
      Map<String, dynamic>? usage;

      switch (_section) {
        case 'agents':
          items = await widget.apiClient.fetchAgents();
          break;
        case 'tasks':
          items = await widget.apiClient.fetchTasks();
          break;
        case 'notifications':
          items = await widget.apiClient.fetchNotifications();
          break;
        case 'voice':
          voice = await widget.apiClient.fetchVoiceState();
          break;
        case 'models':
          items = await widget.apiClient.fetchModelProviders();
          usage = await widget.apiClient.fetchModelUsage();
          break;
        case 'devices':
          items = await widget.apiClient.fetchDevices();
          break;
        case 'logs':
          items = await widget.apiClient.fetchAuditLogs();
          break;
        case 'research':
          items = await widget.apiClient.fetchResearchReports();
          break;
      }

      if (!mounted) return;
      setState(() {
        _items = items;
        _voiceState = voice;
        _usage = usage;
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

  @override
  Widget build(BuildContext context) {
    final sections = <String, String>{
      'agents': 'Agents',
      'tasks': 'Tasks',
      'notifications': 'Notifications',
      'voice': 'Voice',
      'models': 'AI Models',
      'devices': 'Devices',
      'logs': 'Audit Logs',
      'research': 'Research',
    };

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: sections.entries.map((entry) {
              final selected = _section == entry.key;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(entry.value),
                  selected: selected,
                  onSelected: (_) {
                    setState(() => _section = entry.key);
                    _load();
                  },
                ),
              );
            }).toList(),
          ),
        ),
        if (_section == 'tasks')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    decoration: const InputDecoration(
                      hintText: 'New task title...',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    if (_inputCtrl.text.trim().isEmpty) return;
                    await widget.apiClient.createTask(_inputCtrl.text.trim());
                    _inputCtrl.clear();
                    await _load();
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
          ),
        if (_section == 'notifications')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  await widget.apiClient.triggerTestCall();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Incoming AI call triggered! Check Status tab.')),
                    );
                  }
                  await _load();
                },
                icon: const Icon(Icons.phone_in_talk),
                label: const Text('Test In-App AI Call'),
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : _section == 'voice'
                      ? ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            Card(
                              child: ListTile(
                                title: Text('Voice State: ${_voiceState?['state'] ?? 'idle'}'),
                                subtitle: Text(
                                    'Wake Word: ${_voiceState?['profile']?['wake_word'] ?? 'Hey DIAN'}'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () async {
                                if (_voiceListening) {
                                  await _stt.stop();
                                  if (mounted) setState(() => _voiceListening = false);
                                  return;
                                }
                                final ok = await _stt.initialize();
                                if (!ok) return;
                                setState(() => _voiceListening = true);
                                await _stt.listen(
                                  localeId: 'id_ID',
                                  onResult: (r) async {
                                    if (!mounted) return;
                                    setState(() => _voiceResult = r.recognizedWords);
                                    if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
                                      setState(() => _voiceListening = false);
                                      final reply = await widget.apiClient.sendChatMessage(
                                        'voice-cmd',
                                        r.recognizedWords.trim(),
                                      );
                                      final txt = reply['content']?.toString() ?? 'Siap.';
                                      if (mounted) setState(() => _voiceResult = txt);
                                      await _tts.setLanguage('id-ID');
                                      await _tts.speak(txt);
                                    }
                                  },
                                );
                              },
                              icon: Icon(_voiceListening ? Icons.mic : Icons.mic_none),
                              label: Text(_voiceListening ? 'Listening... Tap to stop' : 'Speak Voice Command'),
                            ),
                            if (_voiceResult.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Text(_voiceResult),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: ['idle', 'listening', 'processing', 'speaking'].map((s) {
                                return FilledButton.tonal(
                                  onPressed: () async {
                                    await widget.apiClient.setVoiceState(s);
                                    await _load();
                                  },
                                  child: Text(s),
                                );
                              }).toList(),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _items.length + (_section == 'models' && _usage != null ? 1 : 0),
                          itemBuilder: (context, idx) {
                            if (_section == 'models' && _usage != null && idx == 0) {
                              final sum = _usage!['summary'] as Map<String, dynamic>? ?? {};
                              return Card(
                                child: ListTile(
                                  title: Text('Requests: ${sum['total_requests'] ?? 0}'),
                                  subtitle: Text(
                                      'Prompt: ${sum['total_prompt_tokens'] ?? 0} • Completion: ${sum['total_completion_tokens'] ?? 0}'),
                                ),
                              );
                            }
                            final item = _items[_section == 'models' && _usage != null ? idx - 1 : idx];
                            return Card(
                              child: _buildItemTile(item),
                            );
                          },
                        ),
        ),
      ],
    );
  }

  Widget _buildItemTile(dynamic item) {
    switch (_section) {
      case 'agents':
        final enabled = item['is_enabled'] == true;
        return SwitchListTile(
          title: Text(item['name'] ?? ''),
          subtitle: Text('Risk: ${item['risk_tier']}'),
          value: enabled,
          onChanged: (_) async {
            await widget.apiClient.toggleAgent(item['slug'], enabled);
            await _load();
          },
        );
      case 'tasks':
        final done = item['status'] == 'completed';
        return ListTile(
          title: Text(item['title'] ?? ''),
          subtitle: Text('Status: ${item['status']} • Priority: ${item['priority']}'),
          trailing: done
              ? const Icon(Icons.check_circle, color: Colors.greenAccent)
              : IconButton(
                  icon: const Icon(Icons.check),
                  onPressed: () async {
                    await widget.apiClient.completeTask(item['id']);
                    await _load();
                  },
                ),
        );
      case 'notifications':
        return ListTile(
          title: Text(item['title'] ?? ''),
          subtitle: Text(item['body'] ?? ''),
          trailing: item['acknowledged_at'] != null
              ? const Text('Acked')
              : TextButton(
                  onPressed: () async {
                    await widget.apiClient.ackNotification(item['id']);
                    await _load();
                  },
                  child: const Text('Ack'),
                ),
        );
      case 'models':
        return ListTile(
          title: Text('${item['provider']} (${item['status']})'),
          subtitle: Text('Model: ${item['default_model']}'),
        );
      case 'devices':
        return ListTile(
          title: Text(item['name'] ?? ''),
          subtitle: Text('${item['device_type']} • ${item['platform']} • ${item['status']}'),
        );
      case 'logs':
        return ListTile(
          title: Text('${item['action']} (${item['outcome']})'),
          subtitle: Text('Agent: ${item['agent_slug'] ?? '-'} • ${item['created_at']}'),
        );
      case 'research':
        return ListTile(
          title: Text(item['query'] ?? ''),
          subtitle: Text(item['summary'] ?? ''),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
