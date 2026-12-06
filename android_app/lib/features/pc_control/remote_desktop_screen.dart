import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/jarvis_theme.dart';
import 'pc_control_provider.dart';

class RemoteDesktopScreen extends ConsumerStatefulWidget {
  const RemoteDesktopScreen({super.key, required this.pcName});

  final String pcName;

  @override
  ConsumerState<RemoteDesktopScreen> createState() =>
      _RemoteDesktopScreenState();
}

class _RemoteDesktopScreenState extends ConsumerState<RemoteDesktopScreen> {
  final TextEditingController _textController = TextEditingController();

  double _sensitivity = 1.8;
  Offset _pendingMoveDelta = Offset.zero;
  Timer? _moveFlushTimer;
  String _lastActionLabel = 'Siap • Geser area trackpad untuk menggerakkan kursor';

  @override
  void dispose() {
    _moveFlushTimer?.cancel();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _sendInput(
    String action, {
    Map<String, dynamic> payload = const {},
    String? label,
  }) async {
    if (label != null && mounted) {
      setState(() => _lastActionLabel = label);
    }
    await ref
        .read(pcControlProvider.notifier)
        .sendRemoteInput(action, payload: payload);
  }

  void _queueTrackpadDelta(Offset delta) {
    _pendingMoveDelta += delta * _sensitivity;
    _moveFlushTimer ??= Timer(const Duration(milliseconds: 70), () {
      final dx = _pendingMoveDelta.dx.round();
      final dy = _pendingMoveDelta.dy.round();
      _pendingMoveDelta = Offset.zero;
      _moveFlushTimer = null;
      if (dx != 0 || dy != 0) {
        _sendInput('move', payload: {'dx': dx, 'dy': dy});
      }
    });
  }

  Future<void> _sendTypedText({bool withEnter = false}) async {
    final text = _textController.text;
    if (text.isNotEmpty) {
      await _sendInput(
        'type_text',
        payload: {'text': text},
        label: 'Ketik: "$text"',
      );
      _textController.clear();
    }
    if (withEnter) {
      await _sendInput('key_enter', label: 'Enter');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JarvisColors.background,
      appBar: AppBar(
        backgroundColor: JarvisColors.surface,
        titleSpacing: 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Remote Mouse & Keyboard • ${widget.pcName}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            Text(
              _lastActionLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: JarvisColors.cyan,
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<double>(
            tooltip: 'Sensitivitas Kursor',
            icon: const Icon(Icons.speed, color: JarvisColors.cyan),
            onSelected: (v) => setState(() {
              _sensitivity = v;
              _lastActionLabel = 'Sensitivitas: ${v}x';
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 1.0, child: Text('Sensitivitas Lambat (1.0x)')),
              PopupMenuItem(value: 1.8, child: Text('Sensitivitas Normal (1.8x)')),
              PopupMenuItem(value: 2.8, child: Text('Sensitivitas Cepat (2.8x)')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Large Precision Trackpad + Right-edge Scroll Strip
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _sendInput('click', label: 'Klik Kiri'),
                      onDoubleTap: () =>
                          _sendInput('double_click', label: 'Double Klik'),
                      onLongPress: () =>
                          _sendInput('right_click', label: 'Klik Kanan'),
                      onPanUpdate: (details) =>
                          _queueTrackpadDelta(details.delta),
                      child: Container(
                        decoration: BoxDecoration(
                          color: JarvisColors.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: JarvisColors.cyan.withValues(alpha: 0.35),
                            width: 1.4,
                          ),
                        ),
                        child: const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.touch_app_outlined,
                                size: 44,
                                color: JarvisColors.cyan,
                              ),
                              SizedBox(height: 10),
                              Text(
                                'TRACKPAD MOUSE',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                  color: JarvisColors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Geser = Gerak Kursor\nTap = Klik Kiri • 2x Tap = Double Klik\nTahan = Klik Kanan',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.45,
                                  color: JarvisColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Dedicated vertical scroll bar
                  SizedBox(
                    width: 48,
                    child: Column(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _sendInput('scroll',
                                payload: {'delta': 5}, label: 'Scroll Atas'),
                            child: Container(
                              decoration: BoxDecoration(
                                color: JarvisColors.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color:
                                      JarvisColors.cyan.withValues(alpha: 0.25),
                                ),
                              ),
                              child: const Center(
                                child: Icon(Icons.keyboard_arrow_up,
                                    color: JarvisColors.cyan, size: 28),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _sendInput('scroll',
                                payload: {'delta': -5}, label: 'Scroll Bawah'),
                            child: Container(
                              decoration: BoxDecoration(
                                color: JarvisColors.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color:
                                      JarvisColors.cyan.withValues(alpha: 0.25),
                                ),
                              ),
                              child: const Center(
                                child: Icon(Icons.keyboard_arrow_down,
                                    color: JarvisColors.cyan, size: 28),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Mouse Click Buttons
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () => _sendInput('click', label: 'Klik Kiri'),
                    child: const Text('Klik Kiri'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () =>
                        _sendInput('double_click', label: 'Double Klik'),
                    child: const Text('2x'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    onPressed: () =>
                        _sendInput('right_click', label: 'Klik Kanan'),
                    child: const Text('Klik Kanan'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Keyboard Text Input Bar
          Container(
            color: JarvisColors.surface,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _textController,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'Ketik teks ke PC...',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _sendTypedText(withEnter: true),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: () => _sendTypedText(withEnter: false),
                  icon: const Icon(Icons.send, size: 18),
                  tooltip: 'Kirim Teks',
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  onPressed: () => _sendTypedText(withEnter: true),
                  icon: const Icon(Icons.keyboard_return, size: 18),
                  tooltip: 'Kirim + Enter',
                ),
              ],
            ),
          ),

          // Navigation, Shortcut & Media Keys
          Container(
            color: JarvisColors.surface,
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            child: Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _keyChip('Enter', () => _sendInput('key_enter', label: 'Enter')),
                      _keyChip('Backspace', () => _sendInput('key_backspace', label: 'Backspace')),
                      _keyChip('Space', () => _sendInput('key_space', label: 'Space')),
                      _keyChip('Esc', () => _sendInput('key_escape', label: 'Esc')),
                      _keyChip('Tab', () => _sendInput('key_tab', label: 'Tab')),
                      _keyChip('↑', () => _sendInput('key_up', label: 'Panah Atas')),
                      _keyChip('↓', () => _sendInput('key_down', label: 'Panah Bawah')),
                      _keyChip('←', () => _sendInput('key_left', label: 'Panah Kiri')),
                      _keyChip('→', () => _sendInput('key_right', label: 'Panah Kanan')),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _keyChip('Alt+Tab', () => _sendInput('key_alt_tab', label: 'Alt+Tab')),
                      _keyChip('Win', () => _sendInput('key_win', label: 'Windows Key')),
                      _keyChip('Ctrl+C', () => _sendInput('key_combo', payload: {'keys': ['ctrl', 'c']}, label: 'Ctrl+C')),
                      _keyChip('Ctrl+V', () => _sendInput('key_combo', payload: {'keys': ['ctrl', 'v']}, label: 'Ctrl+V')),
                      _keyChip('Ctrl+A', () => _sendInput('key_combo', payload: {'keys': ['ctrl', 'a']}, label: 'Ctrl+A')),
                      _keyChip('Ctrl+Z', () => _sendInput('key_combo', payload: {'keys': ['ctrl', 'z']}, label: 'Ctrl+Z')),
                      _keyChip('Ctrl+W', () => _sendInput('key_combo', payload: {'keys': ['ctrl', 'w']}, label: 'Ctrl+W')),
                      _keyChip('Play/Pause', () => _sendInput('key_combo', payload: {'keys': ['play_pause']}, label: 'Play/Pause')),
                      _keyChip('Next', () => _sendInput('key_combo', payload: {'keys': ['next_track']}, label: 'Next Track')),
                      _keyChip('Prev', () => _sendInput('key_combo', payload: {'keys': ['prev_track']}, label: 'Prev Track')),
                      _keyChip('Vol -', () => _sendInput('key_combo', payload: {'keys': ['volume_down']}, label: 'Volume -')),
                      _keyChip('Vol +', () => _sendInput('key_combo', payload: {'keys': ['volume_up']}, label: 'Volume +')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _keyChip(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(
        visualDensity: VisualDensity.compact,
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onPressed: onTap,
      ),
    );
  }
}
