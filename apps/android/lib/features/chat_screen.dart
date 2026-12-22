import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../core/api_client.dart';
import 'call_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final SpeechToText _stt = SpeechToText();

  Map<String, List<Map<String, String>>> _dailyHistory = {};
  String _selectedDate = _todayKey();
  String? _conversationId;
  bool _sending = false;
  bool _listening = false;

  static String _todayKey() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _stt.stop();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final loaded = await widget.apiClient.loadDailyChatHistory();
    if (!mounted) return;
    setState(() {
      _dailyHistory = loaded;
      _dailyHistory.putIfAbsent(_todayKey(), () => []);
      if (!_dailyHistory.containsKey(_selectedDate)) {
        _selectedDate = _todayKey();
      }
    });
  }

  Future<void> _appendMessage(Map<String, String> msg) async {
    final today = _todayKey();
    await widget.apiClient.saveDailyChatMessage(today, msg);
    if (!mounted) return;
    setState(() {
      _selectedDate = today;
      final list = _dailyHistory[today] ?? <Map<String, String>>[];
      list.add(msg);
      _dailyHistory[today] = list;
    });
  }

  Future<void> _send([String? overrideText]) async {
    final text = (overrideText ?? _controller.text).trim();
    if (text.isEmpty || _sending) return;
    if (overrideText == null) _controller.clear();

    await _appendMessage({'role': 'user', 'content': text});
    setState(() => _sending = true);

    try {
      String convId = _conversationId ?? 'relay';
      if (_conversationId == null) {
        try {
          convId = await widget.apiClient.createConversation('Android Session');
          _conversationId = convId;
        } catch (_) {}
      }
      final reply = await widget.apiClient.sendChatMessage(convId, text);
      await _appendMessage({
        'role': 'assistant',
        'content': reply['content']?.toString() ?? '',
        'model': reply['model']?.toString() ?? '',
      });
    } catch (e) {
      await _appendMessage({'role': 'system', 'content': e.toString()});
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _stt.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }

    final available = await _stt.initialize();
    if (!available) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Microphone permission required for voice input.')),
        );
      }
      return;
    }

    setState(() => _listening = true);
    await _stt.listen(
      localeId: 'id_ID',
      listenFor: const Duration(seconds: 15),
      pauseFor: const Duration(seconds: 2),
      onResult: (result) {
        if (!mounted) return;
        _controller.text = result.recognizedWords;
        if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
          setState(() => _listening = false);
          _send(result.recognizedWords.trim());
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dates = _dailyHistory.keys.toList()..sort((a, b) => b.compareTo(a));
    final messages = _dailyHistory[_selectedDate] ?? [];

    return Column(
      children: [
        if (dates.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              itemCount: dates.length,
              itemBuilder: (context, idx) {
                final date = dates[idx];
                final label = date == _todayKey() ? 'Today ($date)' : date;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 12)),
                    selected: _selectedDate == date,
                    onSelected: (_) => setState(() => _selectedDate = date),
                  ),
                );
              },
            ),
          ),
        Expanded(
          child: messages.isEmpty
              ? const Center(
                  child: Text(
                    'Start a conversation or speak to Dian AI',
                    style: TextStyle(color: Color(0xFF71717A), fontSize: 13),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final m = messages[index];
                    final isUser = m['role'] == 'user';
                    final isSystem = m['role'] == 'system';
                    return Align(
                      alignment: isSystem
                          ? Alignment.center
                          : (isUser ? Alignment.centerRight : Alignment.centerLeft),
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.78,
                        ),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSystem
                              ? const Color(0x1AF87171)
                              : (isUser ? const Color(0xFF1C1F26) : const Color(0xFF15171C)),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSystem
                                ? const Color(0x40F87171)
                                : Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isUser ? 'You' : (isSystem ? 'System' : 'Dian AI'),
                              style: const TextStyle(fontSize: 11, color: Color(0xFF71717A)),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              m['content'] ?? '',
                              style: TextStyle(
                                fontSize: 14,
                                color: isSystem ? const Color(0xFFF87171) : const Color(0xFFEDEDEF),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: const Color(0xFF111318),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: _toggleMic,
                tooltip: 'Speak command',
                icon: Icon(
                  _listening ? Icons.mic : Icons.mic_none,
                  size: 20,
                  color: _listening ? const Color(0xFF38BDF8) : const Color(0xFFA1A1AA),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => CallScreen(apiClient: widget.apiClient)),
                ),
                tooltip: 'Real-time AI Call',
                icon: const Icon(Icons.call_outlined, size: 20, color: Color(0xFFA1A1AA)),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  controller: _controller,
                  decoration: const InputDecoration(
                    hintText: 'Message Dian AI',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _sending ? null : () => _send(),
                icon: _sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_upward, size: 18),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
