// lib/widgets/week_chart.dart
//
// Calories for the last seven days as thin bars, with the goal as a dashed
// line. Tap a bar to open that day.

import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/diary_date.dart';
import '../utils/formatting.dart';

class WeekChart extends StatelessWidget {
  final List<(DiaryDate, double?)> week;
  final double goal;
  final ValueChanged<DiaryDate> onDayTap;

  const WeekChart({
    super.key,
    required this.week,
    required this.goal,
    required this.onDayTap,
  });

  static const double _plotHeight = 128;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final today = week.last.$1;
    final highest = week.fold<double>(goal, (m, d) => math.max(m, d.$2 ?? 0));
    // Headroom, so the tallest bar's number fits above it.
    final top = highest <= 0 ? 1.0 : highest * 1.18;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CustomPaint(
          foregroundPainter: goal <= 0
              ? null
              : _GoalLine(
                  fraction: goal / top,
                  height: _plotHeight,
                  color: muted,
                ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (day, calories) in week)
                Expanded(
                  child: Semantics(
                    button: true,
                    excludeSemantics: true,
                    label:
                        '${formatDay(day, today)}: ${calories == null ? 'nothing logged' : '${formatWhole(calories)} calories'}',
                    onTap: () => onDayTap(day),
                    child: InkWell(
                      onTap: () => onDayTap(day),
                      borderRadius: BorderRadius.circular(8),
                      child: Column(
                        children: [
                          SizedBox(
                            height: _plotHeight,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: 22,
                                height: calories == null
                                    ? 0
                                    : math.max(3, _plotHeight * calories / top),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Container(
                            height: 1,
                            color: theme.colorScheme.outlineVariant,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            DateFormat.E()
                                .format(day.toLocalMidnight())
                                .substring(0, 1),
                            textScaler: MediaQuery.textScalerOf(context)
                                .clamp(maxScaleFactor: 1.6),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: day == today
                                  ? theme.colorScheme.onSurface
                                  : muted,
                              fontWeight: day == today ? FontWeight.w800 : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (goal > 0)
          Row(
            children: [
              CustomPaint(
                size: const Size(20, 2),
                painter: _GoalLine(fraction: 0.5, height: 2, color: muted),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your goal, ${formatWhole(goal)} kcal',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _GoalLine extends CustomPainter {
  final double fraction;
  final double height;
  final Color color;

  const _GoalLine({
    required this.fraction,
    required this.height,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final y = height * (1 - fraction);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 6, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GoalLine old) =>
      old.fraction != fraction || old.color != color || old.height != height;
}
