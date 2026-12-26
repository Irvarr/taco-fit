// lib/widgets/nutrient_row.dart
//
// A single row in the Nutrients section.
// Designed to be extended: add more nutrient types without rewriting the page.

import 'package:material_ui/material_ui.dart';

class NutrientRow extends StatelessWidget {
  final String label;
  final double value;
  final String unit;
  final double? goal;       // null = no goal line shown
  final Color?  accentColor;
  final bool    isSubRow;   // indent sub-nutrients (e.g. saturated fat under fat)

  const NutrientRow({
    super.key,
    required this.label,
    required this.value,
    this.unit        = 'g',
    this.goal,
    this.accentColor,
    this.isSubRow    = false,
  });

  @override
  Widget build(BuildContext context) {
    final color    = accentColor ?? const Color(0xFF636366);
    final hasGoal  = goal != null && goal! > 0;
    final progress = hasGoal ? (value / goal!).clamp(0.0, 1.0) : 0.0;
    final isOver   = hasGoal && value > goal!;

    return Padding(
      padding: EdgeInsets.only(
        left:   isSubRow ? 16.0 : 0.0,
        bottom: 0,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                if (isSubRow)
                  const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: isSubRow ? 13 : 14,
                      fontWeight:
                          isSubRow ? FontWeight.w400 : FontWeight.w500,
                      color: const Color(0xFF1C1C1E),
                    ),
                  ),
                ),
                Text(
                  '${value.toStringAsFixed(1)} $unit',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: isOver
                        ? const Color(0xFFEF5350)
                        : const Color(0xFF1C1C1E),
                  ),
                ),
                if (hasGoal) ...[
                  const SizedBox(width: 4),
                  Text(
                    '/ ${goal!.toStringAsFixed(0)}$unit',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFAEAEB2),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (hasGoal)
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: const Color(0xFFF2F2F7),
                valueColor: AlwaysStoppedAnimation<Color>(
                  isOver ? const Color(0xFFEF5350) : color,
                ),
                minHeight: 3,
              ),
            ),
          const Divider(height: 1, color: Color(0xFFF2F2F7)),
        ],
      ),
    );
  }
}

// ─── MacroDonut — simple canvas pie for macro split display ───────────────────

class MacroDonut extends StatelessWidget {
  final double proteinPct;
  final double carbsPct;
  final double fatsPct;
  final double size;

  const MacroDonut({
    super.key,
    required this.proteinPct,
    required this.carbsPct,
    required this.fatsPct,
    this.size = 120,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width:  size,
      height: size,
      child: CustomPaint(
        painter: _DonutPainter(
          proteinPct: proteinPct,
          carbsPct:   carbsPct,
          fatsPct:    fatsPct,
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final double proteinPct;
  final double carbsPct;
  final double fatsPct;

  _DonutPainter({
    required this.proteinPct,
    required this.carbsPct,
    required this.fatsPct,
  });

  static const _colors = [
    Color(0xFF5C6BC0), // protein — indigo
    Color(0xFFFF8A65), // carbs   — coral
    Color(0xFF26A69A), // fat     — teal
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final total = proteinPct + carbsPct + fatsPct;
    if (total <= 0) return;

    final center      = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width / 2;
    final strokeWidth = outerRadius * 0.32;

    final paint = Paint()
      ..style       = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap   = StrokeCap.butt;

    final values = [proteinPct, carbsPct, fatsPct];
    double startAngle = -3.14159 / 2; // start at top

    for (int i = 0; i < values.length; i++) {
      final sweep = 2 * 3.14159 * (values[i] / total);
      paint.color = _colors[i];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius - strokeWidth / 2),
        startAngle,
        sweep - 0.04, // small gap between segments
        false,
        paint,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.proteinPct != proteinPct ||
      old.carbsPct   != carbsPct   ||
      old.fatsPct    != fatsPct;
}
