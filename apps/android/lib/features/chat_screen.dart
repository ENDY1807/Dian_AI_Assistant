import 'package:flutter/material.dart';
import '../core/api_client.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.apiClient});

  final DianApiClient apiClient;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final List<Map<String, String>> _messages = [];
  String? _conversationId;
  bool _sending = false;
  bool _micActive = false;
  bool _inCall = false;

  Future<void> _send([String? overrideText]) async {
    final text = (overrideText ?? _controller.text).trim();
    if (text.isEmpty || _sending) return;
    if (overrideText == null) _controller.clear();
    setState(() {
      _messages.add({'role': 'user', 'content': text});
      _sending = true;
    });

    try {
      String convId = _conversationId ?? 'relay';
      if (_conversationId == null) {
        try {
          convId = await widget.apiClient.createConversation('Android Session');
          _conversationId = convId;
        } catch (_) {
          // Falls back seamlessly to Supabase Cloud Relay
        }
      }
      final reply = await widget.apiClient.sendChatMessage(convId, text);
      if (!mounted) return;
      setState(() {
        _messages.add({
          'role': 'assistant',
          'content': reply['content']?.toString() ?? '',
          'model': reply['model']?.toString() ?? '',
        });
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add({'role': 'system', 'content': e.toString()});
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleMic() async {
    final next = !_micActive;
    setState(() => _micActive = next);
    try {
      await widget.apiClient.setVoiceState(next ? 'listening' : 'idle');
    } catch (_) {}
    if (next && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Voice listening active. Speak or type to send.')),
      );
    }
  }

  Future<void> _toggleCall() async {
    final next = !_inCall;
    setState(() => _inCall = next);
    if (next) {
      try {
        await widget.apiClient.triggerTestCall();
      } catch (_) {}
      await _send('Halo Dian, saya sedang menelepon kamu. Ada informasi penting apa?');
    } else {
      try {
        await widget.apiClient.setVoiceState('idle');
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (_inCall || _micActive)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF15171C),
              border: Border(
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _inCall ? const Color(0xFF34D399) : const Color(0xFF38BDF8),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _inCall ? 'Live voice call with Dian AI' : 'Microphone listening',
                  style: const TextStyle(fontSize: 12, color: Color(0xFFA1A1AA)),
                ),
              ],
            ),
          ),
        Expanded(
          child: _messages.isEmpty
              ? const Center(
                  child: Text(
                    'Start a conversation with Dian AI',
                    style: TextStyle(color: Color(0xFF71717A), fontSize: 13),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    final m = _messages[index];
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
                tooltip: 'Microphone',
                icon: Icon(
                  _micActive ? Icons.mic : Icons.mic_none,
                  size: 20,
                  color: _micActive ? const Color(0xFF38BDF8) : const Color(0xFFA1A1AA),
                ),
              ),
              IconButton(
                onPressed: _toggleCall,
                tooltip: 'Voice Call',
                icon: Icon(
                  _inCall ? Icons.call_end : Icons.call_outlined,
                  size: 20,
                  color: _inCall ? const Color(0xFFF87171) : const Color(0xFFA1A1AA),
                ),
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
