import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../core/api_client.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.apiClient,
    this.initialMessage,
  });

  final DianApiClient apiClient;
  final String? initialMessage;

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
    await _tts.setSpeechRate(0.5);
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

  Future<void> _speakText(String text) async {
    if (!mounted) return;
    setState(() {
      _speaking = true;
      _statusText = 'Dian AI speaking...';
    });
    await _tts.speak(text);
  }

  Future<void> _startListening() async {
    if (!_sttReady || _muted || _processing || _speaking) return;
    setState(() {
      _liveTranscript = '';
      _statusText = 'Listening...';
    });
    await _stt.listen(
      localeId: 'id_ID',
      listenFor: const Duration(seconds: 15),
      pauseFor: const Duration(seconds: 2),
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
      _statusText = 'Thinking...';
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
    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                children: [
                  const Text(
                    'Dian AI',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_formatDuration(_elapsedSeconds)}  •  $_statusText',
                    style: const TextStyle(fontSize: 13, color: Color(0xFFA1A1AA)),
                  ),
                ],
              ),
              Column(
                children: [
                  Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      color: const Color(0xFF15171C),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _speaking
                            ? const Color(0xFF38BDF8)
                            : Colors.white.withValues(alpha: 0.12),
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      _speaking ? Icons.graphic_eq : Icons.mic_none,
                      size: 44,
                      color: _speaking ? const Color(0xFF38BDF8) : const Color(0xFFEDEDEF),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_liveTranscript.isNotEmpty)
                    Text(
                      '"$_liveTranscript"',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, color: Color(0xFFEDEDEF)),
                    ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF15171C),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                    child: Text(
                      _lastReply,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, color: Color(0xFFA1A1AA)),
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
                        _startListening();
                      }
                    },
                  ),
                  _CallControlButton(
                    icon: Icons.call_end,
                    label: 'End',
                    danger: true,
                    onTap: () => Navigator.pop(context),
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
      ),
    );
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
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: Border.all(
                color: danger ? Colors.transparent : Colors.white.withValues(alpha: 0.12),
              ),
            ),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFFA1A1AA))),
      ],
    );
  }
}
