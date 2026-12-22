import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../core/api_client.dart';
import '../widgets/dian_hud_ring.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.apiClient,
    this.initialMessage,
    this.embedded = false,
  });

  final DianApiClient apiClient;
  final String? initialMessage;
  final bool embedded;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  Timer? _callTimer;
  int _elapsedSeconds = 0;
  bool _muted = false;
  bool _speakerOn = true;
  bool _sttReady = false;
  bool _processing = false;
  bool _speaking = false;
  String _statusText = 'Connecting...';
  String _liveTranscript = '';
  late String _lastReply;

  @override
  void initState() {
    super.initState();
    _lastReply = widget.initialMessage ?? 'Halo, ada yang bisa saya bantu?';
    _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });
    _initVoiceCall();
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    _stt.stop();
    _tts.stop();
    super.dispose();
  }

  Future<void> _initVoiceCall() async {
    await _tts.setLanguage('id-ID');
    await _tts.setSpeechRate(0.55);
    _tts.setCompletionHandler(() {
      if (!mounted) return;
      setState(() => _speaking = false);
      if (!_muted && _sttReady) {
        _startListening();
      }
    });

    _sttReady = await _stt.initialize(
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' && _liveTranscript.trim().isNotEmpty && !_processing) {
          _sendVoiceTurn(_liveTranscript.trim());
        }
      },
    );

    if (!mounted) return;
    setState(() {
      _statusText = _sttReady ? 'Listening...' : 'Mic permission required';
    });
    await _speakText(_lastReply);
  }

  /// Interrupt AI speech immediately (barge-in) and start listening to the user.
  Future<void> _interruptAndListen() async {
    if (_speaking) {
      await _tts.stop();
      if (mounted) setState(() => _speaking = false);
    }
    if (!_muted && _sttReady && !_processing) {
      await _startListening();
    }
  }

  Future<void> _speakText(String text) async {
    if (!mounted) return;
    setState(() {
      _speaking = true;
      _statusText = 'Dian AI speaking...';
    });
    // Start listening in parallel on devices that support duplex audio so user can barge in
    if (_sttReady && !_muted) {
      _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: 'id_ID',
          listenFor: const Duration(seconds: 8),
          pauseFor: const Duration(milliseconds: 900),
        ),
        onResult: (result) {
          if (!mounted) return;
          if (result.recognizedWords.trim().isNotEmpty) {
            if (_speaking) {
              _tts.stop();
              setState(() => _speaking = false);
            }
            setState(() => _liveTranscript = result.recognizedWords);
            if (result.finalResult) {
              _sendVoiceTurn(result.recognizedWords.trim());
            }
          }
        },
      );
    }
    await _tts.speak(text);
  }

  Future<void> _startListening() async {
    if (!_sttReady || _muted || _processing) return;
    if (_speaking) {
      await _tts.stop();
      setState(() => _speaking = false);
    }
    setState(() {
      _liveTranscript = '';
      _statusText = 'Listening...';
    });
    await _stt.listen(
      listenOptions: SpeechListenOptions(
        localeId: 'id_ID',
        listenFor: const Duration(seconds: 8),
        pauseFor: const Duration(milliseconds: 900),
      ),
      onResult: (result) {
        if (!mounted) return;
        setState(() => _liveTranscript = result.recognizedWords);
        if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
          _sendVoiceTurn(result.recognizedWords.trim());
        }
      },
    );
  }

  Future<void> _sendVoiceTurn(String text) async {
    await _stt.stop();
    if (!mounted) return;
    setState(() {
      _processing = true;
      _statusText = 'Responding...';
    });
    try {
      final reply = await widget.apiClient.sendChatMessage('voice-call', text);
      final content = reply['content']?.toString() ?? 'Siap.';
      if (!mounted) return;
      setState(() {
        _lastReply = content;
        _processing = false;
      });
      await _speakText(content);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _lastReply = e.toString();
        _processing = false;
        _statusText = 'Listening...';
      });
      if (!_muted && _sttReady) _startListening();
    }
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              children: [
                Text(
                  '${_formatDuration(_elapsedSeconds)}  •  $_statusText',
                  style: const TextStyle(fontSize: 13, color: Color(0xFFA1A1AA)),
                ),
              ],
            ),
            Column(
              children: [
                DianHudRing(
                  isSpeaking: _speaking,
                  isListening: !_speaking && !_muted && !_processing,
                  onTap: _interruptAndListen,
                ),
                const SizedBox(height: 20),
                if (_liveTranscript.isNotEmpty)
                  Text(
                    '"$_liveTranscript"',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14, color: Color(0xFFEDEDEF)),
                  ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF15171C),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Text(
                    _lastReply,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: Color(0xFFA1A1AA)),
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _CallControlButton(
                  icon: _muted ? Icons.mic_off : Icons.mic,
                  label: _muted ? 'Unmute' : 'Mute',
                  active: _muted,
                  onTap: () {
                    setState(() => _muted = !_muted);
                    if (_muted) {
                      _stt.stop();
                    } else {
                      _interruptAndListen();
                    }
                  },
                ),
                if (!widget.embedded)
                  _CallControlButton(
                    icon: Icons.call_end,
                    label: 'End',
                    danger: true,
                    onTap: () => Navigator.pop(context),
                  )
                else
                  _CallControlButton(
                    icon: Icons.stop_circle_outlined,
                    label: 'Interrupt',
                    onTap: _interruptAndListen,
                  ),
                _CallControlButton(
                  icon: _speakerOn ? Icons.volume_up : Icons.hearing,
                  label: 'Speaker',
                  active: _speakerOn,
                  onTap: () async {
                    setState(() => _speakerOn = !_speakerOn);
                    await _tts.setVolume(_speakerOn ? 1.0 : 0.4);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (widget.embedded) {
      return Container(color: const Color(0xFF0E0F12), child: content);
    }
    return Scaffold(backgroundColor: const Color(0xFF0E0F12), body: content);
  }
}

class _CallControlButton extends StatelessWidget {
  const _CallControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final bg = danger
        ? const Color(0xFFEF4444)
        : (active ? const Color(0xFF1C1F26) : const Color(0xFF15171C));
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: Border.all(
                color: danger ? Colors.transparent : Colors.white.withValues(alpha: 0.12),
              ),
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFFA1A1AA))),
      ],
    );
  }
}
