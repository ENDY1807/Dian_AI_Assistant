import 'dart:async';
import 'dart:typed_data';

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
  final TransformationController _transformController =
      TransformationController();

  Uint8List? _frameBytes;
  bool _viaLan = false;
  bool _streaming = true;
  bool _trackpadMode = false;
  bool _showKeyboard = false;
  bool _lowBandwidth = false;
  bool _fetching = false;
  String? _statusText = 'Menghubungkan ke layar PC...';
  Offset? _lastTapNormalized;
  Offset _pendingMoveDelta = Offset.zero;
  Timer? _moveFlushTimer;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _fetchFrame();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (mounted && _streaming) {
        _fetchFrame();
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _moveFlushTimer?.cancel();
    _textController.dispose();
    _transformController.dispose();
    super.dispose();
  }

  Future<void> _fetchFrame() async {
    if (_fetching) return;
    _fetching = true;
    try {
      final res = await ref.read(pcControlProvider.notifier).fetchScreenFrame(
            maxWidth: _lowBandwidth ? 720 : 1024,
            quality: _lowBandwidth ? 40 : 55,
          );
      if (!mounted) return;
      setState(() {
        _viaLan = res.viaLan;
        if (res.bytes != null && res.bytes!.isNotEmpty) {
          _frameBytes = res.bytes;
          _statusText = null;
        } else if (!res.online) {
          _statusText = 'PC sedang offline atau PC Agent belum aktif.';
        } else {
          _statusText = 'Menunggu frame layar dari PC...';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusText = 'Gagal memuat layar: $e';
        });
      }
    } finally {
      _fetching = false;
    }
  }

  Future<void> _sendInput(
    String action, {
    Map<String, dynamic> payload = const {},
  }) async {
    await ref
        .read(pcControlProvider.notifier)
        .sendRemoteInput(action, payload: payload);
    // Refresh screen shortly after input so user sees the effect quickly.
    Future.delayed(const Duration(milliseconds: 220), () {
      if (mounted && _streaming) _fetchFrame();
    });
  }

  Offset? _toNormalized(Offset localPos, Size boxSize) {
    if (boxSize.width <= 0 || boxSize.height <= 0) return null;
    final nx = (localPos.dx / boxSize.width).clamp(0.0, 1.0);
    final ny = (localPos.dy / boxSize.height).clamp(0.0, 1.0);
    return Offset(nx, ny);
  }

  void _queueTrackpadDelta(Offset delta) {
    _pendingMoveDelta += delta * 1.8;
    _moveFlushTimer ??= Timer(const Duration(milliseconds: 90), () {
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
      await _sendInput('type_text', payload: {'text': text});
      _textController.clear();
    }
    if (withEnter) {
      await _sendInput('key_enter');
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
              'Remote PC • ${widget.pcName}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            Text(
              _viaLan ? 'LAN Direct (Cepat)' : 'Cloud Relay (Jarak Jauh)',
              style: TextStyle(
                fontSize: 11,
                color: _viaLan ? JarvisColors.online : JarvisColors.cyan,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _trackpadMode ? 'Mode Sentuh Layar' : 'Mode Trackpad',
            icon: Icon(
              _trackpadMode ? Icons.touch_app : Icons.mouse,
              color: JarvisColors.cyan,
            ),
            onPressed: () => setState(() => _trackpadMode = !_trackpadMode),
          ),
          IconButton(
            tooltip: _lowBandwidth ? 'Kualitas Normal' : 'Hemat Data',
            icon: Icon(
              _lowBandwidth ? Icons.data_saver_on : Icons.hd_outlined,
              color: _lowBandwidth ? JarvisColors.warning : JarvisColors.textSecondary,
            ),
            onPressed: () => setState(() => _lowBandwidth = !_lowBandwidth),
          ),
          IconButton(
            tooltip: _streaming ? 'Jeda Stream' : 'Lanjut Stream',
            icon: Icon(
              _streaming ? Icons.pause_circle_outline : Icons.play_circle_outline,
              color: _streaming ? JarvisColors.online : JarvisColors.textSecondary,
            ),
            onPressed: () {
              setState(() => _streaming = !_streaming);
              if (_streaming) _fetchFrame();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Container(
              color: Colors.black,
              alignment: Alignment.center,
              child: _frameBytes == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: JarvisColors.cyan),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            _statusText ?? 'Memuat layar PC...',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: JarvisColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    )
                  : InteractiveViewer(
                      transformationController: _transformController,
                      minScale: 1.0,
                      maxScale: 4.0,
                      panEnabled: !_trackpadMode,
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              LayoutBuilder(
                                builder: (imgCtx, imgConstraints) {
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapUp: _trackpadMode
                                        ? (_) => _sendInput('click')
                                        : (details) {
                                            final box = imgCtx.findRenderObject()
                                                as RenderBox?;
                                            if (box == null) return;
                                            final norm = _toNormalized(
                                              details.localPosition,
                                              box.size,
                                            );
                                            if (norm == null) return;
                                            setState(
                                                () => _lastTapNormalized = norm);
                                            _sendInput('click', payload: {
                                              'x': norm.dx,
                                              'y': norm.dy,
                                            });
                                          },
                                    onDoubleTapDown: _trackpadMode
                                        ? null
                                        : (details) {
                                            final box = imgCtx.findRenderObject()
                                                as RenderBox?;
                                            if (box == null) return;
                                            final norm = _toNormalized(
                                              details.localPosition,
                                              box.size,
                                            );
                                            if (norm == null) return;
                                            _sendInput('double_click', payload: {
                                              'x': norm.dx,
                                              'y': norm.dy,
                                            });
                                          },
                                    onLongPressStart: _trackpadMode
                                        ? null
                                        : (details) {
                                            final box = imgCtx.findRenderObject()
                                                as RenderBox?;
                                            if (box == null) return;
                                            final norm = _toNormalized(
                                              details.localPosition,
                                              box.size,
                                            );
                                            if (norm == null) return;
                                            _sendInput('right_click', payload: {
                                              'x': norm.dx,
                                              'y': norm.dy,
                                            });
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              const SnackBar(
                                                content: Text('Klik kanan dikirim'),
                                                duration: Duration(
                                                    milliseconds: 700),
                                              ),
                                            );
                                          },
                                    onPanUpdate: _trackpadMode
                                        ? (details) =>
                                            _queueTrackpadDelta(details.delta)
                                        : null,
                                    child: Image.memory(
                                      _frameBytes!,
                                      gaplessPlayback: true,
                                      fit: BoxFit.contain,
                                    ),
                                  );
                                },
                              ),
                              if (_lastTapNormalized != null && !_trackpadMode)
                                Positioned(
                                  left: 12,
                                  top: 8,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'Tap (${(_lastTapNormalized!.dx * 100).round()}%, ${(_lastTapNormalized!.dy * 100).round()}%)',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: JarvisColors.cyan,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
            ),
          ),

          // Trackpad quick mouse bar when in trackpad mode
          if (_trackpadMode)
            Container(
              color: JarvisColors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _sendInput('click'),
                      child: const Text('Klik Kiri'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _sendInput('double_click'),
                      child: const Text('Double Klik'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _sendInput('right_click'),
                      child: const Text('Klik Kanan'),
                    ),
                  ),
                ],
              ),
            ),

          // Optional keyboard input bar
          if (_showKeyboard)
            Container(
              color: JarvisColors.surface,
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      autofocus: true,
                      style: const TextStyle(fontSize: 14),
                      decoration: const InputDecoration(
                        hintText: 'Ketik teks ke PC...',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _sendTypedText(withEnter: true),
                    ),
                  ),
                  const SizedBox(width: 8),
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

          // Bottom control strip
          Container(
            color: JarvisColors.surface,
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ActionChip(
                    avatar: Icon(
                      _showKeyboard
                          ? Icons.keyboard_hide
                          : Icons.keyboard_alt_outlined,
                      size: 16,
                      color: JarvisColors.cyan,
                    ),
                    label: Text(_showKeyboard ? 'Tutup Ketik' : 'Keyboard'),
                    onPressed: () =>
                        setState(() => _showKeyboard = !_showKeyboard),
                  ),
                  const SizedBox(width: 6),
                  _keyChip('Enter', () => _sendInput('key_enter')),
                  _keyChip('Space', () => _sendInput('key_space')),
                  _keyChip('Backspace', () => _sendInput('key_backspace')),
                  _keyChip('Esc', () => _sendInput('key_escape')),
                  _keyChip('Tab', () => _sendInput('key_tab')),
                  _keyChip('Alt+Tab', () => _sendInput('key_alt_tab')),
                  _keyChip('Win', () => _sendInput('key_win')),
                  _keyChip('Scroll ↑',
                      () => _sendInput('scroll', payload: {'delta': 4})),
                  _keyChip('Scroll ↓',
                      () => _sendInput('scroll', payload: {'delta': -4})),
                  _keyChip(
                      'Play/Pause',
                      () => _sendInput('key_combo',
                          payload: {'keys': ['play_pause']})),
                  _keyChip(
                      'Next',
                      () => _sendInput('key_combo',
                          payload: {'keys': ['next_track']})),
                  _keyChip(
                      'Vol -',
                      () => _sendInput('key_combo',
                          payload: {'keys': ['volume_down']})),
                  _keyChip(
                      'Vol +',
                      () => _sendInput('key_combo',
                          payload: {'keys': ['volume_up']})),
                ],
              ),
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
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onPressed: onTap,
      ),
    );
  }
}
