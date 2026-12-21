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

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    _controller.clear();
    setState(() {
      _messages.add({'role': 'user', 'content': text});
      _sending = true;
    });

    try {
      String convId = _conversationId ?? 'mobile-direct';
      if (_conversationId == null) {
        try {
          convId = await widget.apiClient.createConversation('Android Session');
          _conversationId = convId;
        } catch (e) {
          final key = await widget.apiClient.getGeminiApiKey();
          if (key == null || key.isEmpty) rethrow;
        }
      }
      final reply = await widget.apiClient.sendChatMessage(convId, text);
      setState(() {
        _messages.add({'role': 'assistant', 'content': reply['content']?.toString() ?? ''});
      });
    } catch (e) {
      setState(() {
        _messages.add({'role': 'system', 'content': e.toString()});
      });
    } finally {
      setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final m = _messages[index];
                final isUser = m['role'] == 'user';
                return Align(
                  alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Card(
                    color: isUser ? Colors.cyan.withValues(alpha: 0.2) : null,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(m['content'] ?? ''),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: const InputDecoration(
                      hintText: 'Message DIAN AI...',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
    );
  }
}
