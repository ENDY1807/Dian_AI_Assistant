import 'dart:math' as math;
import 'package:flutter/material.dart';

class DianHudRing extends StatefulWidget {
  const DianHudRing({
    super.key,
    required this.isSpeaking,
    required this.isListening,
    this.label = 'D.I.A.N.',
    this.onTap,
  });

  final bool isSpeaking;
  final bool isListening;
  final String label;
  final VoidCallback? onTap;

  @override
  State<DianHudRing> createState() => _DianHudRingState();
}

class _DianHudRingState extends State<DianHudRing> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return SizedBox(
            width: 240,
            height: 240,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size(240, 240),
                  painter: _JarvisHudPainter(
                    progress: _controller.value,
                    isSpeaking: widget.isSpeaking,
                    isListening: widget.isListening,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 3.5,
                        color: Color(0xFFE0F7FF),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.isSpeaking
                          ? 'SPEAKING • TAP TO INTERRUPT'
                          : (widget.isListening ? 'LISTENING' : 'STANDBY'),
                      style: const TextStyle(
                        fontSize: 9,
                        letterSpacing: 1.4,
                        color: Color(0xFF38BDF8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _JarvisHudPainter extends CustomPainter {
  _JarvisHudPainter({
    required this.progress,
    required this.isSpeaking,
    required this.isListening,
  });

  final double progress;
  final bool isSpeaking;
  final bool isListening;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;
    const cyan = Color(0xFF38BDF8);
    const cyanDim = Color(0x5538BDF8);
    const gold = Color(0xFFFBBF24);

    // Outer segmented ring
    final outerPaint = Paint()
      ..color = cyan
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;
    final rot1 = progress * 2 * math.pi;
    for (var i = 0; i < 4; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        rot1 + i * (math.pi / 2),
        math.pi / 3,
        false,
        outerPaint,
      );
    }

    // Radial tick marks
    final tickPaint = Paint()
      ..color = cyanDim
      ..strokeWidth = 1.5;
    for (var i = 0; i < 48; i++) {
      final a = (i / 48) * 2 * math.pi - rot1 * 0.5;
      final r1 = radius - 10;
      final r2 = radius - (i % 4 == 0 ? 20 : 15);
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * r1, center.dy + math.sin(a) * r1),
        Offset(center.dx + math.cos(a) * r2, center.dy + math.sin(a) * r2),
        tickPaint,
      );
    }

    // Mid glowing cyan band
    final midPaint = Paint()
      ..color = isSpeaking ? cyan : cyanDim
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSpeaking ? 10 : 6;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 28),
      -rot1 * 1.4,
      math.pi * 1.35,
      false,
      midPaint,
    );

    // Gold accent arc (matching reference image)
    final goldPaint = Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 38),
      rot1 * 1.6 + 2.2,
      math.pi * 0.55,
      false,
      goldPaint,
    );

    // Inner core ring
    final innerPaint = Paint()
      ..color = cyan
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawCircle(center, radius - 52, innerPaint);
  }

  @override
  bool shouldRepaint(covariant _JarvisHudPainter oldDelegate) => true;
}
