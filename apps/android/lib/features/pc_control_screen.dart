import 'package:flutter/material.dart';
import '../core/api_client.dart';

class PcControlScreen extends StatefulWidget {
  const PcControlScreen({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<PcControlScreen> createState() => _PcControlScreenState();
}

class _PcControlScreenState extends State<PcControlScreen> {
  final TextEditingController _kbdCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  List<dynamic> _apps = [];
  List<dynamic> _openWindows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _kbdCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await widget.apiClient.fetchPcAppsAndWindows();
      if (!mounted) return;
      setState(() {
        _apps = (data['apps'] as List<dynamic>?) ?? [];
        _openWindows = (data['open_windows'] as List<dynamic>?) ?? [];
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredApps = query.isEmpty
        ? _apps
        : _apps.where((a) => a.toString().toLowerCase().contains(query)).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Mouse Touchpad', style: TextStyle(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onPanUpdate: (details) {
                      final dx = (details.delta.dx * 2.2).round();
                      final dy = (details.delta.dy * 2.2).round();
                      if (dx != 0 || dy != 0) {
                        widget.apiClient.runPcAction('mouse_move', '', dx, dy);
                      }
                    },
                    onTap: () => widget.apiClient.runPcAction('mouse_click', 'left'),
                    onDoubleTap: () => widget.apiClient.runPcAction('mouse_click', 'double'),
                    child: Container(
                      height: 140,
                      width: double.infinity,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E0F12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                      ),
                      child: const Text(
                        'Drag to move cursor • Tap to click',
                        style: TextStyle(color: Color(0xFF71717A), fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => widget.apiClient.runPcAction('mouse_click', 'left'),
                          child: const Text('Left Click'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => widget.apiClient.runPcAction('mouse_click', 'right'),
                          child: const Text('Right Click'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Keyboard Input', style: TextStyle(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _kbdCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Type text to PC',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          final txt = _kbdCtrl.text;
                          if (txt.isEmpty) return;
                          _kbdCtrl.clear();
                          widget.apiClient.runPcAction('keyboard_type', txt);
                        },
                        child: const Text('Send'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ['enter', 'backspace', 'tab', 'esc', 'win'].map((k) {
                      return OutlinedButton(
                        onPressed: () => widget.apiClient.runPcAction('keyboard_key', k),
                        child: Text(k.toUpperCase()),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text('Open Windows (${_openWindows.length})',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          if (_openWindows.isEmpty)
            const Card(child: ListTile(title: Text('No open windows reported')))
          else
            ..._openWindows.map((w) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Card(
                    child: ListTile(
                      dense: true,
                      title: Text(w['title']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                      leading: const Icon(Icons.web_asset, size: 18),
                    ),
                  ),
                )),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Installed PC Apps (${filteredApps.length})',
                  style: Theme.of(context).textTheme.titleSmall),
              IconButton(onPressed: _load, icon: const Icon(Icons.refresh, size: 18)),
            ],
          ),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search PC app',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
          else
            ...filteredApps.map((app) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Card(
                    child: ListTile(
                      dense: true,
                      title: Text(app.toString()),
                      trailing: const Icon(Icons.open_in_new, size: 16),
                      onTap: () {
                        widget.apiClient.runPcAction('launch_app', app.toString());
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Opening $app on PC')),
                        );
                      },
                    ),
                  ),
                )),
        ],
      ),
    );
  }
}
