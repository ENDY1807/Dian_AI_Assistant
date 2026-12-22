import 'package:flutter/material.dart';
import '../core/api_client.dart';

class CommandCenterMoreScreen extends StatefulWidget {
  const CommandCenterMoreScreen({
    super.key,
    required this.apiClient,
    required this.section,
  });

  final DianApiClient apiClient;
  final String section;

  @override
  State<CommandCenterMoreScreen> createState() => _CommandCenterMoreScreenState();
}

class _CommandCenterMoreScreenState extends State<CommandCenterMoreScreen> {
  List<dynamic> _items = [];
  List<dynamic> _customModels = [];
  Map<String, dynamic>? _usage;
  bool _loading = true;
  String? _error;

  final TextEditingController _taskCtrl = TextEditingController();
  final TextEditingController _devNameCtrl = TextEditingController();
  String _devType = 'pc_agent';
  String _devPlatform = 'windows_11';

  final TextEditingController _modelNameCtrl = TextEditingController();
  final TextEditingController _modelUrlCtrl = TextEditingController(text: 'https://api.openai.com/v1');
  final TextEditingController _modelKeyCtrl = TextEditingController();
  final TextEditingController _modelIdCtrl = TextEditingController();
  String _assignedAgent = 'personal_assistant';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CommandCenterMoreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section) {
      _load();
    }
  }

  @override
  void dispose() {
    _taskCtrl.dispose();
    _devNameCtrl.dispose();
    _modelNameCtrl.dispose();
    _modelUrlCtrl.dispose();
    _modelKeyCtrl.dispose();
    _modelIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      List<dynamic> items = [];
      List<dynamic> customModels = [];
      Map<String, dynamic>? usage;

      switch (widget.section) {
        case 'agents':
          items = await widget.apiClient.fetchAgents();
          break;
        case 'tasks':
          items = await widget.apiClient.fetchTasks();
          break;
        case 'models':
          items = await widget.apiClient.fetchModelProviders();
          customModels = await widget.apiClient.fetchCustomModels();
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
        _customModels = customModels;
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

  Future<void> _editAgentPermissions(Map<String, dynamic> agent) async {
    final current = List<String>.from((agent['allowed_scopes'] as List?) ?? []);
    final scopeCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('${agent['name']} Permissions'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: current
                      .map((s) => InputChip(
                            label: Text(s, style: const TextStyle(fontSize: 12)),
                            onDeleted: () => setDialogState(() => current.remove(s)),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: scopeCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Add scope (e.g. pc:app_launch)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final val = scopeCtrl.text.trim();
                        if (val.isNotEmpty && !current.contains(val)) {
                          setDialogState(() => current.add(val));
                          scopeCtrl.clear();
                        }
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                await widget.apiClient.updateAgent(agent['slug'].toString(), allowedScopes: current);
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!));

    if (widget.section == 'devices') {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Connect PC or Smart Home Device', style: TextStyle(fontWeight: FontWeight.w500)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _devNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Device Name',
                        hintText: 'My Workstation / Living Room Hub',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _devType,
                            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                            items: const [
                              DropdownMenuItem(value: 'pc_agent', child: Text('PC Agent')),
                              DropdownMenuItem(value: 'smart_hub', child: Text('Smart Home')),
                              DropdownMenuItem(value: 'desktop', child: Text('Desktop')),
                              DropdownMenuItem(value: 'android', child: Text('Android')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() {
                                  _devType = v;
                                  _devPlatform = v == 'smart_hub' ? 'home_assistant' : 'windows_11';
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            if (_devNameCtrl.text.trim().isEmpty) return;
                            await widget.apiClient.registerDevice(_devNameCtrl.text.trim(), _devType, _devPlatform);
                            _devNameCtrl.clear();
                            await _load();
                          },
                          child: const Text('Add Device'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ..._items.map((d) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      title: Text(d['name'] ?? ''),
                      subtitle: Text('${d['device_type']} • ${d['platform']} • ${d['status']}'),
                    ),
                  ),
                )),
          ],
        ),
      );
    }

    if (widget.section == 'models') {
      final sum = _usage?['summary'] as Map<String, dynamic>? ?? {};
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(
              child: ListTile(
                title: Text('Total Requests: ${sum['total_requests'] ?? 0}'),
                subtitle: Text('Tokens: ${(sum['total_prompt_tokens'] ?? 0) + (sum['total_completion_tokens'] ?? 0)}'),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Add AI Agent Model (Custom API)', style: TextStyle(fontWeight: FontWeight.w500)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _modelNameCtrl,
                      decoration: const InputDecoration(labelText: 'Display Name', isDense: true, border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _modelUrlCtrl,
                      decoration: const InputDecoration(labelText: 'API Base URL', isDense: true, border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _modelKeyCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'API Key', isDense: true, border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _modelIdCtrl,
                      decoration: const InputDecoration(labelText: 'Model ID (e.g. gpt-4o-mini, deepseek-chat)', isDense: true, border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _assignedAgent,
                      decoration: const InputDecoration(labelText: 'Assign to Agent', isDense: true, border: OutlineInputBorder()),
                      items: const [
                        DropdownMenuItem(value: 'personal_assistant', child: Text('Personal Assistant Agent')),
                        DropdownMenuItem(value: 'pc_control', child: Text('PC Control Agent')),
                        DropdownMenuItem(value: 'research', child: Text('Research Agent')),
                        DropdownMenuItem(value: 'smart_home', child: Text('Smart Home Agent')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _assignedAgent = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: () async {
                        if (_modelNameCtrl.text.trim().isEmpty || _modelIdCtrl.text.trim().isEmpty) return;
                        await widget.apiClient.addCustomModel(
                          name: _modelNameCtrl.text.trim(),
                          baseUrl: _modelUrlCtrl.text.trim(),
                          apiKey: _modelKeyCtrl.text.trim(),
                          modelId: _modelIdCtrl.text.trim(),
                          assignedAgent: _assignedAgent,
                        );
                        _modelNameCtrl.clear();
                        _modelKeyCtrl.clear();
                        _modelIdCtrl.clear();
                        await _load();
                      },
                      child: const Text('Add AI Model'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ..._items.map((p) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      title: Text('${p['provider']} (${p['status']})'),
                      subtitle: Text('Default: ${p['default_model']}'),
                    ),
                  ),
                )),
            ..._customModels.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      title: Text('${c['name']} (${c['model_id']})'),
                      subtitle: Text('Agent: ${c['assigned_agent']} • ${c['base_url']}'),
                    ),
                  ),
                )),
          ],
        ),
      );
    }

    return Column(
      children: [
        if (widget.section == 'tasks')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _taskCtrl,
                    decoration: const InputDecoration(
                      hintText: 'New task title',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    if (_taskCtrl.text.trim().isEmpty) return;
                    await widget.apiClient.createTask(_taskCtrl.text.trim());
                    _taskCtrl.clear();
                    await _load();
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _items.length,
              itemBuilder: (context, idx) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(child: _buildItemTile(_items[idx])),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildItemTile(dynamic item) {
    switch (widget.section) {
      case 'agents':
        final enabled = item['is_enabled'] == true;
        final scopes = (item['allowed_scopes'] as List?)?.join(', ') ?? '';
        return ListTile(
          title: Text(item['name'] ?? ''),
          subtitle: Text('Risk: ${item['risk_tier']} • Scopes: $scopes'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Edit Permissions',
                onPressed: () => _editAgentPermissions(Map<String, dynamic>.from(item as Map)),
              ),
              Switch(
                value: enabled,
                onChanged: (_) async {
                  await widget.apiClient.toggleAgent(item['slug'], enabled);
                  await _load();
                },
              ),
            ],
          ),
        );
      case 'tasks':
        final done = item['status'] == 'completed';
        return ListTile(
          title: Text(item['title'] ?? ''),
          subtitle: Text('Status: ${item['status']} • Priority: ${item['priority']}'),
          trailing: done
              ? const Icon(Icons.check_circle, color: Color(0xFF34D399))
              : IconButton(
                  icon: const Icon(Icons.check),
                  onPressed: () async {
                    await widget.apiClient.completeTask(item['id']);
                    await _load();
                  },
                ),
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
