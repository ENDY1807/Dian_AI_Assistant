import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/jarvis_theme.dart';
import '../../core/voice/voice_service.dart';
import '../../core/widgets/jarvis_widgets.dart';
import '../settings/settings_provider.dart';
import 'assistant_provider.dart';

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final _inputCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  bool _isListening = false;
  bool _speakReply = true;

  @override
  void dispose() {
    _inputCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    final reply = await ref.read(assistantProvider.notifier).sendMessage(text);
    if (reply != null && _speakReply) {
      final settings = await ref.read(settingsProvider.future);
      await ref.read(voiceServiceProvider).speak(reply, settings);
    }
  }

  Future<void> _toggleMic() async {
    final voice = ref.read(voiceServiceProvider);
    if (_isListening) {
      await voice.stopListening();
      if (mounted) setState(() => _isListening = false);
      return;
    }

    try {
      final settings = await ref.read(settingsProvider.future);
      setState(() => _isListening = true);
      await voice.startListening(
        localeId: settings.voiceLocale,
        onResult: (words, isFinal) {
          if (!mounted) return;
          _inputCtrl.text = words;
          _inputCtrl.selection = TextSelection.collapsed(offset: words.length);
          if (isFinal) {
            setState(() => _isListening = false);
            _send();
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isListening = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }

  Future<void> _promptTokenDialog() async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: JarvisColors.surface,
        title: const Text('DIAN Access Token'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Masukkan DIAN_API_TOKEN',
            hintText: 'Token dari backend / Supabase Secrets',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () async {
              final val = ctrl.text.trim();
              if (val.isEmpty) return;
              final secure = ref.read(secureStorageProvider);
              await secure.write(AppConstants.secureBackendToken, val);
              await secure.write(AppConstants.securePcAgentToken, val);
              ref.invalidate(settingsProvider);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Token disimpan. Coba kirim pesan lagi.')),
                );
              }
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  void _showHistorySheet(AssistantState state) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: JarvisColors.surface,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: SizedBox(
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Riwayat Percakapan',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: JarvisColors.textPrimary,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      ref.read(assistantProvider.notifier).createNewConversation();
                    },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Baru'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(
                  hintText: 'Cari percakapan...',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (q) =>
                    ref.read(assistantProvider.notifier).searchConversations(q),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: state.conversations.isEmpty
                    ? const Center(
                        child: Text(
                          'Belum ada riwayat percakapan.',
                          style: TextStyle(color: JarvisColors.textSecondary),
                        ),
                      )
                    : ListView.builder(
                        itemCount: state.conversations.length,
                        itemBuilder: (_, i) {
                          final conv = state.conversations[i];
                          final active = conv.id == state.activeConversationId;
                          return ListTile(
                            selected: active,
                            selectedTileColor:
                                JarvisColors.cyan.withValues(alpha: 0.12),
                            title: Text(
                              conv.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              ref
                                  .read(assistantProvider.notifier)
                                  .selectConversation(conv.id);
                            },
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: JarvisColors.offline),
                              onPressed: () {
                                Navigator.pop(ctx);
                                ref
                                    .read(assistantProvider.notifier)
                                    .deleteConversation(conv.id);
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(assistantProvider);

    return asyncState.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: JarvisColors.cyan),
      ),
      error: (err, _) => Center(
        child: Text(
          'Error: $err',
          style: const TextStyle(color: JarvisColors.offline),
        ),
      ),
      data: (chatState) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DIAN AI Assistant',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: JarvisColors.textPrimary,
                        ),
                      ),
                      Text(
                        'Digital Intelligent Assistant Network',
                        style: TextStyle(
                          fontSize: 11,
                          color: JarvisColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: _speakReply ? 'Suara Aktif' : 'Suara Nonaktif',
                  icon: Icon(
                    _speakReply ? Icons.volume_up : Icons.volume_off,
                    color: _speakReply
                        ? JarvisColors.cyan
                        : JarvisColors.textMuted,
                  ),
                  onPressed: () {
                    setState(() => _speakReply = !_speakReply);
                    if (!_speakReply) {
                      ref.read(voiceServiceProvider).stopSpeaking();
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Riwayat Percakapan',
                  icon: const Icon(Icons.history, color: JarvisColors.cyan),
                  onPressed: () => _showHistorySheet(chatState),
                ),
                IconButton(
                  tooltip: 'Percakapan Baru',
                  icon: const Icon(Icons.add_comment_outlined,
                      color: JarvisColors.cyan),
                  onPressed: () => ref
                      .read(assistantProvider.notifier)
                      .createNewConversation(),
                ),
              ],
            ),
          ),
          if (chatState.errorMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: JarvisCard(
                padding: const EdgeInsets.all(10),
                borderColor: JarvisColors.warning.withValues(alpha: 0.7),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: JarvisColors.warning, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        chatState.errorMessage!,
                        style: const TextStyle(
                            fontSize: 12, color: JarvisColors.textPrimary),
                      ),
                    ),
                    TextButton(
                      onPressed: chatState.errorMessage!.contains('401')
                          ? _promptTokenDialog
                          : widget.onOpenSettings,
                      child: Text(
                        chatState.errorMessage!.contains('401')
                            ? 'Isi Token'
                            : 'Settings',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: chatState.messages.isEmpty && !chatState.isThinking
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Halo! Gw DIAN.\nTanya apa aja atau tekan tombol mikrofon untuk ngobrol.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: JarvisColors.textSecondary,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: chatState.messages.length +
                        (chatState.isThinking ? 1 : 0),
                    itemBuilder: (_, index) {
                      if (index == chatState.messages.length) {
                        final streamText = chatState.streamingReply;
                        return _MessageBubble(
                          isUser: false,
                          content: streamText.isEmpty
                              ? 'DIAN sedang berpikir...'
                              : streamText,
                        );
                      }
                      final msg = chatState.messages[index];
                      return _MessageBubble(
                        isUser: msg.role == 'user',
                        content: msg.content,
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            decoration: const BoxDecoration(
              color: JarvisColors.surface,
              border: Border(top: BorderSide(color: JarvisColors.border)),
            ),
            child: Row(
              children: [
                IconButton.filledTonal(
                  tooltip: _isListening ? 'Stop Merekam' : 'Push-to-Talk',
                  onPressed: chatState.isThinking ? null : _toggleMic,
                  style: IconButton.styleFrom(
                    backgroundColor: _isListening
                        ? JarvisColors.offline.withValues(alpha: 0.25)
                        : JarvisColors.cyan.withValues(alpha: 0.16),
                  ),
                  icon: Icon(
                    _isListening ? Icons.stop : Icons.mic,
                    color: _isListening
                        ? JarvisColors.offline
                        : JarvisColors.cyan,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'Tanya DIAN...',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: chatState.isThinking ? null : _send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.isUser, required this.content});

  final bool isUser;
  final String content;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        decoration: BoxDecoration(
          color: isUser
              ? JarvisColors.electricBlue.withValues(alpha: 0.25)
              : JarvisColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isUser
                ? JarvisColors.cyan.withValues(alpha: 0.5)
                : JarvisColors.border,
          ),
        ),
        child: Text(
          content,
          style: const TextStyle(
            fontSize: 14,
            height: 1.4,
            color: JarvisColors.textPrimary,
          ),
        ),
      ),
    );
  }
}
