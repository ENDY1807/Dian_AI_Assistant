import 'package:flutter/material.dart';
import '../core/api_client.dart';

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  List<dynamic> _items = [];
  String? _error;
  bool _loading = true;
  String _layer = 'semantic';
  final TextEditingController _contentCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.apiClient.fetchMemories();
      if (!mounted) return;
      setState(() {
        _items = data;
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

  Future<void> _addMemory() async {
    final text = _contentCtrl.text.trim();
    if (text.isEmpty) return;
    _contentCtrl.clear();
    await widget.apiClient.createMemory(_layer, text);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      DropdownButton<String>(
                        value: _layer,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 'semantic', child: Text('semantic')),
                          DropdownMenuItem(value: 'preference', child: Text('preference')),
                          DropdownMenuItem(value: 'episodic', child: Text('episodic')),
                          DropdownMenuItem(value: 'task', child: Text('task')),
                          DropdownMenuItem(value: 'working', child: Text('working')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _layer = v);
                        },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _contentCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Add memory for Dian AI',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _addMemory(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: _addMemory, child: const Text('Save')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: _items.length,
                        itemBuilder: (context, idx) {
                          final item = _items[idx];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Card(
                              child: ListTile(
                                title: Text(item['content'] ?? ''),
                                subtitle: Text('Layer: ${item['layer']}'),
                                trailing: item['id'] != null
                                    ? IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 18),
                                        onPressed: () async {
                                          try {
                                            await widget.apiClient.deleteMemory(item['id']);
                                            await _load();
                                          } catch (_) {}
                                        },
                                      )
                                    : null,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }
}
