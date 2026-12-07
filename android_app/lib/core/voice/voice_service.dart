import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../features/assistant/assistant_provider.dart';
import '../../features/settings/settings_model.dart';
import '../../features/settings/settings_provider.dart';

final voiceServiceProvider = Provider<VoiceService>((ref) {
  return VoiceService();
});

class ContinuousVoiceState {
  const ContinuousVoiceState({
    this.isListening = false,
    this.isMutedByUser = false,
    this.isAvailable = true,
    this.lastHeard = '',
    this.statusText = 'Siap mendengarkan',
  });

  final bool isListening;
  final bool isMutedByUser;
  final bool isAvailable;
  final String lastHeard;
  final String statusText;

  ContinuousVoiceState copyWith({
    bool? isListening,
    bool? isMutedByUser,
    bool? isAvailable,
    String? lastHeard,
    String? statusText,
  }) {
    return ContinuousVoiceState(
      isListening: isListening ?? this.isListening,
      isMutedByUser: isMutedByUser ?? this.isMutedByUser,
      isAvailable: isAvailable ?? this.isAvailable,
      lastHeard: lastHeard ?? this.lastHeard,
      statusText: statusText ?? this.statusText,
    );
  }
}

final continuousVoiceProvider =
    NotifierProvider<ContinuousVoiceNotifier, ContinuousVoiceState>(
  ContinuousVoiceNotifier.new,
);

/// Manages continuous hands-free listening with voice-controlled mute/pause.
class ContinuousVoiceNotifier extends Notifier<ContinuousVoiceState> {
  static const _mutePhrases = [
    'jangan mendengar dulu',
    'jangan dengar dulu',
    'diam dulu',
    'stop mendengar',
    'matikan mic',
    'mute mic',
    'berhenti mendengar',
  ];

  bool _processingCommand = false;
  Timer? _restartTimer;

  @override
  ContinuousVoiceState build() {
    ref.onDispose(() => _restartTimer?.cancel());
    return const ContinuousVoiceState();
  }

  static bool isMuteCommand(String text) {
    final lower = text.toLowerCase().trim();
    return _mutePhrases.any((p) => lower.contains(p));
  }

  Future<void> startIfEnabled() async {
    final settings = await ref.read(settingsProvider.future);
    if (!settings.alwaysListen || state.isMutedByUser) return;
    await _beginListeningLoop();
  }

  Future<void> toggleMic() async {
    final voice = ref.read(voiceServiceProvider);
    if (state.isListening) {
      _restartTimer?.cancel();
      await voice.stopListening();
      state = state.copyWith(
        isListening: false,
        isMutedByUser: true,
        statusText: 'Mic dijeda oleh pengguna',
      );
    } else {
      state = state.copyWith(
        isMutedByUser: false,
        statusText: 'Mengaktifkan mic...',
      );
      await _beginListeningLoop();
    }
  }

  Future<void> _beginListeningLoop() async {
    if (state.isMutedByUser || _processingCommand) return;
    final voice = ref.read(voiceServiceProvider);
    final settings = await ref.read(settingsProvider.future);

    try {
      final ok = await voice
          .initStt(onStatus: _handleSttStatus)
          .timeout(const Duration(seconds: 4), onTimeout: () => false);
      if (!ok) {
        state = state.copyWith(
          isListening: false,
          isAvailable: false,
          statusText: 'Mic / Speech Recognition tidak tersedia',
        );
        return;
      }

      state = state.copyWith(
        isListening: true,
        isAvailable: true,
        statusText: 'Mic aktif • Mendengarkan...',
      );

      await voice.startListening(
        localeId: settings.voiceLocale,
        onResult: (words, isFinal) async {
          state = state.copyWith(lastHeard: words);
          if (!isFinal || words.trim().isEmpty || _processingCommand) return;

          _processingCommand = true;
          await voice.stopListening();

          if (isMuteCommand(words)) {
            state = state.copyWith(
              isListening: false,
              isMutedByUser: true,
              statusText: 'Mic dijeda ("jangan mendengar dulu")',
            );
            await voice.speak(
              'Siap, mic gw matiin dulu. Tekan tombol mic kalau butuh gw lagi.',
              settings,
            );
            _processingCommand = false;
            return;
          }

          state = state.copyWith(
            isListening: false,
            statusText: 'Memproses perintah...',
          );
          final reply =
              await ref.read(assistantProvider.notifier).sendMessage(words);
          if (reply != null && reply.trim().isNotEmpty) {
            state = state.copyWith(statusText: 'DIAN menjawab...');
            await voice.speak(reply, settings);
          } else {
            final err = ref.read(assistantProvider).value?.errorMessage ??
                'Maaf, backend DIAN belum tersambung.';
            state = state.copyWith(statusText: err);
            await voice.speak(err, settings);
          }
          _processingCommand = false;

          if (!state.isMutedByUser && settings.alwaysListen) {
            _scheduleRestart();
          }
        },
      );
    } catch (_) {
      state = state.copyWith(
        isListening: false,
        isAvailable: false,
        statusText: 'Gagal mengaktifkan mic',
      );
    }
  }

  void _handleSttStatus(String status) {
    if ((status == 'done' || status == 'notListening') &&
        !_processingCommand &&
        !state.isMutedByUser) {
      _scheduleRestart();
    }
  }

  void _scheduleRestart() {
    _restartTimer?.cancel();
    _restartTimer = Timer(const Duration(milliseconds: 600), () {
      if (!state.isMutedByUser && !_processingCommand) {
        _beginListeningLoop();
      }
    });
  }
}

/// Lightweight Push-to-Talk & Continuous STT + Natural Male Indonesian TTS service.
class VoiceService {
  VoiceService({
    SpeechToText? stt,
    FlutterTts? tts,
  })  : _stt = stt ?? SpeechToText(),
        _tts = tts ?? FlutterTts();

  final SpeechToText _stt;
  final FlutterTts _tts;
  bool _sttInitialized = false;
  bool _isSpeaking = false;

  bool get isSpeaking => _isSpeaking;

  Future<bool> initStt({void Function(String status)? onStatus}) async {
    if (_sttInitialized) return true;
    _sttInitialized = await _stt.initialize(onStatus: onStatus);
    return _sttInitialized;
  }

  Future<void> startListening({
    required String localeId,
    required void Function(String words, bool isFinal) onResult,
  }) async {
    await stopSpeaking(); // Support interruption
    final ok = await initStt();
    if (!ok) {
      throw StateError('Speech recognition tidak tersedia atau izin mikrofon ditolak.');
    }
    await _stt.listen(
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        localeId: localeId.replaceAll('-', '_'),
      ),
      onResult: (result) {
        onResult(result.recognizedWords, result.finalResult);
      },
    );
  }

  Future<void> stopListening() async {
    if (_stt.isListening) {
      await _stt.stop();
    }
  }

  static String sanitizeForSpeech(String raw) {
    return raw
        .replaceAll(RegExp(r'```[\s\S]*?```'), ', kode sudah disiapkan, ')
        .replaceAll(RegExp(r'https?://\S+'), 'tautan')
        .replaceAll(RegExp(r'\*\*|\*|`|#{1,6}\s?|[•▪▫◦]'), '')
        .replaceAll(RegExp(r'\s+[-–—]\s+'), ', ')
        .replaceAll(RegExp(r'\n+'), ', ')
        .replaceAll(RegExp(r',\s*,+'), ', ')
        .trim();
  }

  static int _scoreMaleVoice(Map v, String langPrefix) {
    final locale = (v['locale'] ?? '').toString().toLowerCase();
    final name = (v['name'] ?? '').toString().toLowerCase();
    if (!locale.startsWith(langPrefix)) return -999;

    var score = 0;
    if (name.contains('network') ||
        name.contains('neural') ||
        name.contains('wavenet') ||
        name.contains('natural') ||
        name.contains('studio')) {
      score += 100;
    }
    // Strongly prefer Indonesian male voices over female voices by default
    if (name.contains('idd') ||
        name.contains('male') ||
        name.contains('ardi') ||
        name.contains('ardiansyah')) {
      score += 60;
    }
    if (name.contains('idc') ||
        name.contains('ide') ||
        name.contains('dfz') ||
        name.contains('female') ||
        name.contains('gadis')) {
      score -= 30;
    }
    if (name.contains('local')) {
      score -= 40;
    }
    return score;
  }

  static String _friendlyVoiceLabel(String rawName, String locale) {
    final lower = rawName.toLowerCase();
    final isHd = lower.contains('network') ||
        lower.contains('neural') ||
        lower.contains('wavenet') ||
        lower.contains('natural');
    final hdTag = isHd ? 'HD' : 'Local';
    if (lower.contains('idd') || lower.contains('ardi') || lower.contains('male')) {
      return 'Cowok ($hdTag) • $rawName';
    }
    if (lower.contains('idc') ||
        lower.contains('ide') ||
        lower.contains('dfz') ||
        lower.contains('gadis') ||
        lower.contains('female')) {
      return 'Cewek ($hdTag) • $rawName';
    }
    return '$locale ($hdTag) • $rawName';
  }

  Future<List<Map<String, String>>> getAvailableVoices(String voiceLocale) async {
    try {
      final voices = await _tts.getVoices;
      if (voices is! List) return [];
      final langPrefix = voiceLocale.split('-').first.toLowerCase();
      final filtered = voices
          .cast<Map>()
          .where((v) =>
              (v['locale'] ?? '').toString().toLowerCase().startsWith(langPrefix))
          .toList()
        ..sort((a, b) =>
            _scoreMaleVoice(b, langPrefix).compareTo(_scoreMaleVoice(a, langPrefix)));
      return filtered.map((v) {
        final name = (v['name'] ?? '').toString();
        final locale = (v['locale'] ?? '').toString();
        return {
          'name': name,
          'locale': locale,
          'label': _friendlyVoiceLabel(name, locale),
        };
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> speak(String text, JarvisSettings settings) async {
    final cleanText = sanitizeForSpeech(text);
    if (cleanText.isEmpty) return;
    await stopSpeaking();
    await _tts.setLanguage(settings.voiceLocale);
    await _tts.setSpeechRate(settings.voiceRate);
    await _tts.setPitch(settings.voicePitch);
    await _tts.setVolume(settings.voiceVolume);

    try {
      final voices = await _tts.getVoices;
      if (voices is List) {
        final langPrefix =
            settings.voiceLocale.split('-').first.toLowerCase();
        Map? chosen;
        if (settings.voiceName.isNotEmpty) {
          for (final v in voices.cast<Map>()) {
            if ((v['name'] ?? '').toString() == settings.voiceName) {
              chosen = v;
              break;
            }
          }
        }
        if (chosen == null) {
          final candidates = voices
              .cast<Map>()
              .where((v) => _scoreMaleVoice(v, langPrefix) > -500)
              .toList()
            ..sort((a, b) => _scoreMaleVoice(b, langPrefix)
                .compareTo(_scoreMaleVoice(a, langPrefix)));
          if (candidates.isNotEmpty) {
            chosen = candidates.first;
          }
        }
        if (chosen != null) {
          await _tts.setVoice({
            'name': chosen['name'].toString(),
            'locale': chosen['locale'].toString(),
          });
        }
      }
    } catch (_) {}

    _isSpeaking = true;
    await _tts.awaitSpeakCompletion(true);
    _tts.setCompletionHandler(() => _isSpeaking = false);
    _tts.setCancelHandler(() => _isSpeaking = false);
    await _tts.speak(cleanText);
    _isSpeaking = false;
  }

  Future<void> stopSpeaking() async {
    _isSpeaking = false;
    await _tts.stop();
  }
}
