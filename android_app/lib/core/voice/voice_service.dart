import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../features/settings/settings_model.dart';

final voiceServiceProvider = Provider<VoiceService>((ref) {
  return VoiceService();
});

/// Lightweight Push-to-Talk STT + Natural Male Indonesian TTS service (Phase 3).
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

  Future<bool> initStt() async {
    if (_sttInitialized) return true;
    _sttInitialized = await _stt.initialize();
    return _sttInitialized;
  }

  Future<void> startListening({
    required String localeId,
    required void Function(String words, bool isFinal) onResult,
  }) async {
    await stopSpeaking(); // Support interruption when user taps mic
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

  Future<void> speak(String text, JarvisSettings settings) async {
    if (text.trim().isEmpty) return;
    await stopSpeaking();
    await _tts.setLanguage(settings.voiceLocale);
    await _tts.setSpeechRate(settings.voiceRate);
    await _tts.setPitch(settings.voicePitch);
    await _tts.setVolume(settings.voiceVolume);

    // Prefer an Indonesian male voice if the device TTS engine exposes one.
    try {
      final voices = await _tts.getVoices;
      if (voices is List) {
        final maleId = voices.cast<Map>().where((v) {
          final locale = (v['locale'] ?? '').toString().toLowerCase();
          final name = (v['name'] ?? '').toString().toLowerCase();
          return locale.startsWith(
                settings.voiceLocale.split('-').first.toLowerCase(),
              ) &&
              (name.contains('male') ||
                  name.contains('idd') ||
                  name.contains('id-id-x-idd') ||
                  name.contains('ardiansyah'));
        }).toList();
        if (maleId.isNotEmpty) {
          await _tts.setVoice({
            'name': maleId.first['name'].toString(),
            'locale': maleId.first['locale'].toString(),
          });
        }
      }
    } catch (_) {
      // Fallback gracefully to default language + medium-low male pitch.
    }

    _isSpeaking = true;
    _tts.setCompletionHandler(() => _isSpeaking = false);
    _tts.setCancelHandler(() => _isSpeaking = false);
    await _tts.speak(text);
  }

  Future<void> stopSpeaking() async {
    _isSpeaking = false;
    await _tts.stop();
  }
}
