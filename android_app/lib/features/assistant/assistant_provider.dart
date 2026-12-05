import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/constants/app_constants.dart';
import '../../core/database/local_database.dart';
import '../../core/voice/voice_service.dart';
import '../../router/jarvis_shell.dart';
import '../home/home_status_provider.dart';
import '../pc_control/pc_control_provider.dart';
import '../settings/settings_provider.dart';

class AssistantState {
  const AssistantState({
    this.conversations = const [],
    this.activeConversationId,
    this.messages = const [],
    this.searchQuery = '',
    this.isThinking = false,
    this.streamingReply = '',
    this.errorMessage,
  });

  final List<ConversationRecord> conversations;
  final String? activeConversationId;
  final List<ChatMessageRecord> messages;
  final String searchQuery;
  final bool isThinking;
  final String streamingReply;
  final String? errorMessage;

  AssistantState copyWith({
    List<ConversationRecord>? conversations,
    String? activeConversationId,
    bool clearActiveConversation = false,
    List<ChatMessageRecord>? messages,
    String? searchQuery,
    bool? isThinking,
    String? streamingReply,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AssistantState(
      conversations: conversations ?? this.conversations,
      activeConversationId: clearActiveConversation
          ? null
          : (activeConversationId ?? this.activeConversationId),
      messages: messages ?? this.messages,
      searchQuery: searchQuery ?? this.searchQuery,
      isThinking: isThinking ?? this.isThinking,
      streamingReply: streamingReply ?? this.streamingReply,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final assistantProvider =
    AsyncNotifierProvider<AssistantNotifier, AssistantState>(
  AssistantNotifier.new,
);

/// Manages DIAN AI conversations, offline SQLite history, and WebSocket/REST chat.
class AssistantNotifier extends AsyncNotifier<AssistantState> {
  @override
  Future<AssistantState> build() async {
    final db = ref.read(localDatabaseProvider);
    final convs = await db.getConversations();
    final activeId = convs.isNotEmpty ? convs.first.id : null;
    final msgs =
        activeId != null ? await db.getMessages(activeId) : <ChatMessageRecord>[];
    return AssistantState(
      conversations: convs,
      activeConversationId: activeId,
      messages: msgs,
    );
  }

  Future<void> searchConversations(String query) async {
    final current = state.value ?? const AssistantState();
    final db = ref.read(localDatabaseProvider);
    final convs = await db.getConversations(query: query);
    state = AsyncData(current.copyWith(conversations: convs, searchQuery: query));
  }

  Future<void> selectConversation(String id) async {
    final current = state.value ?? const AssistantState();
    final db = ref.read(localDatabaseProvider);
    final msgs = await db.getMessages(id);
    state = AsyncData(
      current.copyWith(
        activeConversationId: id,
        messages: msgs,
        clearError: true,
      ),
    );
  }

  static String _newUuidV4() {
    final rng = Random();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> createNewConversation() async {
    final current = state.value ?? const AssistantState();
    final db = ref.read(localDatabaseProvider);
    final now = DateTime.now();
    final id = _newUuidV4();
    final conv = ConversationRecord(
      id: id,
      title: 'Percakapan Baru',
      createdAt: now,
      updatedAt: now,
    );
    await db.upsertConversation(conv);
    final convs = await db.getConversations(query: current.searchQuery);
    state = AsyncData(
      current.copyWith(
        conversations: convs,
        activeConversationId: id,
        messages: [],
        clearError: true,
      ),
    );
  }

  Future<void> deleteConversation(String id) async {
    final current = state.value ?? const AssistantState();
    final db = ref.read(localDatabaseProvider);
    await db.deleteConversation(id);
    final convs = await db.getConversations(query: current.searchQuery);
    final nextId = current.activeConversationId == id
        ? (convs.isNotEmpty ? convs.first.id : null)
        : current.activeConversationId;
    final msgs =
        nextId != null ? await db.getMessages(nextId) : <ChatMessageRecord>[];
    state = AsyncData(
      current.copyWith(
        conversations: convs,
        activeConversationId: nextId,
        clearActiveConversation: nextId == null,
        messages: msgs,
      ),
    );
  }

  Future<String?> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final db = ref.read(localDatabaseProvider);
    final secure = ref.read(secureStorageProvider);
    final settings = await ref.read(settingsProvider.future);

    var current = state.value ?? const AssistantState();
    var convId = current.activeConversationId;
    final now = DateTime.now();

    if (convId == null) {
      convId = _newUuidV4();
      final title = trimmed.length > 36 ? '${trimmed.substring(0, 36)}...' : trimmed;
      await db.upsertConversation(
        ConversationRecord(
          id: convId,
          title: title,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    final userMsg = ChatMessageRecord(
      id: 'msg_${now.millisecondsSinceEpoch}_u',
      conversationId: convId,
      role: 'user',
      content: trimmed,
      createdAt: now,
    );
    await db.insertMessage(userMsg);

    final updatedMsgs = await db.getMessages(convId);
    final updatedConvs = await db.getConversations(query: current.searchQuery);
    current = current.copyWith(
      conversations: updatedConvs,
      activeConversationId: convId,
      messages: updatedMsgs,
      isThinking: true,
      streamingReply: '',
      clearError: true,
    );
    state = AsyncData(current);

    if (settings.offlineModeForced) {
      state = AsyncData(
        current.copyWith(
          isThinking: false,
          errorMessage: 'Offline Mode aktif. Matikan Force Offline di Settings untuk chat dengan DIAN Backend.',
        ),
      );
      return null;
    }

    final baseUrl = settings.backendUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (baseUrl.isEmpty) {
      state = AsyncData(
        current.copyWith(
          isThinking: false,
          errorMessage: 'DIAN Backend URL belum dikonfigurasi di Settings.',
        ),
      );
      return null;
    }

    final token = (await secure.read(AppConstants.secureBackendToken)) ?? '';

    try {
      final reply = await _streamViaWebSocketOrRest(
        baseUrl: baseUrl,
        token: token,
        conversationId: convId,
        message: trimmed,
        onChunk: (partial) {
          final latest = state.value ?? current;
          state = AsyncData(latest.copyWith(streamingReply: partial));
        },
      );

      final replyTime = DateTime.now();
      await db.insertMessage(
        ChatMessageRecord(
          id: 'msg_${replyTime.millisecondsSinceEpoch}_a',
          conversationId: convId,
          role: 'assistant',
          content: reply,
          createdAt: replyTime,
        ),
      );

      final finalMsgs = await db.getMessages(convId);
      final finalConvs = await db.getConversations(query: current.searchQuery);
      state = AsyncData(
        current.copyWith(
          conversations: finalConvs,
          activeConversationId: convId,
          messages: finalMsgs,
          isThinking: false,
          streamingReply: '',
        ),
      );
      return reply;
    } catch (e) {
      state = AsyncData(
        current.copyWith(
          isThinking: false,
          streamingReply: '',
          errorMessage: 'Gagal terhubung ke DIAN Backend: $e',
        ),
      );
      return null;
    }
  }

  Future<String> _streamViaWebSocketOrRest({
    required String baseUrl,
    required String token,
    required String conversationId,
    required String message,
    required void Function(String partial) onChunk,
  }) async {
    // Prefer WebSocket streaming for FastAPI; use REST directly for Supabase Edge Functions.
    if (!AppConstants.isSupabaseUrl(baseUrl)) {
      try {
        final wsBase = baseUrl.startsWith('https://')
            ? baseUrl.replaceFirst('https://', 'wss://')
            : baseUrl.replaceFirst('http://', 'ws://');
        final uri = Uri.parse(
          '$wsBase/ws/chat/$conversationId?token=${Uri.encodeComponent(token)}',
        );
        final channel = WebSocketChannel.connect(uri);
        await channel.ready.timeout(const Duration(seconds: 4));

        final completer = Completer<String>();
        final buffer = StringBuffer();

        final sub = channel.stream.listen(
          (raw) {
            final decoded = jsonDecode(raw as String) as Map<String, dynamic>;
            final type = decoded['type'];
            if (type == 'chunk') {
              buffer.write(decoded['content'] ?? '');
              onChunk(buffer.toString());
            } else if (type == 'done') {
              if (!completer.isCompleted) {
                completer.complete(
                  (decoded['content'] as String?) ?? buffer.toString(),
                );
              }
            } else if (type == 'error') {
              if (!completer.isCompleted) {
                completer.completeError(
                  Exception(decoded['detail'] ?? 'AI error'),
                );
              }
            }
          },
          onError: (err) {
            if (!completer.isCompleted) completer.completeError(err);
          },
          onDone: () {
            if (!completer.isCompleted) {
              completer.completeError(
                  Exception('WebSocket closed unexpectedly'));
            }
          },
        );

        channel.sink.add(jsonEncode({'message': message}));
        final result =
            await completer.future.timeout(const Duration(seconds: 35));
        await sub.cancel();
        await channel.sink.close();
        return result;
      } catch (_) {
        // Fall back to REST below.
      }
    }

    final isUuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(conversationId);
    final endpoint = AppConstants.backendEndpoint(baseUrl, '/chat/send');
    final resp = await http
        .post(
          Uri.parse(endpoint),
          headers: {
            'Content-Type': 'application/json',
            if (token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            if (!AppConstants.isSupabaseUrl(baseUrl) || isUuid)
              'conversation_id': conversationId,
            'message': message,
          }),
        )
        .timeout(const Duration(seconds: 35));
    if (resp.statusCode >= 400) {
      throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final clientActions = (data['client_actions'] as List?) ?? const [];
    await _handleClientActions(clientActions);
    final msg = data['message'] as Map<String, dynamic>;
    return msg['content'] as String;
  }

  Future<void> _handleClientActions(List<dynamic> actions) async {
    for (final raw in actions) {
      if (raw is! Map<String, dynamic>) continue;
      final action = (raw['action'] ?? '').toString();
      final tab = (raw['tab'] ?? '').toString();
      switch (action) {
        case 'navigate_tab':
          const tabIndexMap = {
            'home': 0,
            'assistant': 1,
            'smart_home': 2,
            'pc_control': 3,
            'memory': 4,
            'settings': 5,
          };
          final idx = tabIndexMap[tab];
          if (idx != null) {
            ref.read(selectedTabProvider.notifier).setTab(idx);
          }
          break;
        case 'refresh_status':
          await ref.read(homeStatusProvider.notifier).refresh(silent: true);
          await ref.read(pcControlProvider.notifier).refresh(silent: true);
          break;
        case 'mute_mic':
          final voiceState = ref.read(continuousVoiceProvider);
          if (voiceState.isListening) {
            await ref.read(continuousVoiceProvider.notifier).toggleMic();
          }
          break;
        case 'low_ram_on':
          await ref
              .read(settingsProvider.notifier)
              .updatePerformanceFlags(lowRamMode: true);
          break;
        case 'low_ram_off':
          await ref
              .read(settingsProvider.notifier)
              .updatePerformanceFlags(lowRamMode: false);
          break;
      }
    }
  }
}
