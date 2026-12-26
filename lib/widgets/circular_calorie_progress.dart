// lib/widgets/circular_calorie_progress.dart
//
// Circular progress ring for calorie tracking, MFP-style.
// Pure CustomPainter — no external chart library needed.

import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

class CircularCalorieProgress extends StatelessWidget {
  final double consumed;
  final double goal;
  final double size;
  final Color progressColor;
  final Color overColor;
  final Color trackColor;

  const CircularCalorieProgress({
    super.key,
    required this.consumed,
    required this.goal,
    this.size         = 140,
    this.progressColor = const Color(0xFFE8622A),
    this.overColor     = const Color(0xFFEF5350),
    this.trackColor    = const Color(0xFF3A3A3C),
  });

  @override
  Widget build(BuildContext context) {
    final progress = goal > 0 ? (consumed / goal).clamp(0.0, 1.0) : 0.0;
    final isOver   = consumed > goal;
    final color    = isOver ? overColor : progressColor;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          progress:    progress,
          ringColor:   color,
          trackColor:  trackColor,
          strokeWidth: size * 0.09,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                consumed.toStringAsFixed(0),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: size * 0.22,
                  fontWeight: FontWeight.bold,
                  height: 1.1,
                ),
              ),
              Text(
                'kcal',
                style: TextStyle(
                  color: const Color(0xFF8A8A8E),
                  fontSize: size * 0.10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color ringColor;
  final Color trackColor;
  final double strokeWidth;

  _RingPainter({
    required this.progress,
    required this.ringColor,
    required this.trackColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color       = trackColor
      ..style       = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap   = StrokeCap.round;

    final progressPaint = Paint()
      ..color       = ringColor
      ..style       = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap   = StrokeCap.round;

    // Track (full circle)
    canvas.drawCircle(center, radius, trackPaint);

    // Progress arc — starts at top (-π/2), sweeps clockwise
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress   != progress   ||
      old.ringColor  != ringColor  ||
      old.trackColor != trackColor ||
      old.strokeWidth != strokeWidth;
}
