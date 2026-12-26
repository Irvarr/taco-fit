// lib/widgets/macro_summary_row.dart
//
// Reusable row of three macro cards (Protein / Carbs / Fat).
// Accepts raw doubles so it can be used by Home, Nutrition, and History screens.

import 'package:material_ui/material_ui.dart';

class MacroSummaryRow extends StatelessWidget {
  final double consumedProtein;
  final double consumedCarbs;
  final double consumedFats;
  final double goalProtein;
  final double goalCarbs;
  final double goalFats;

  const MacroSummaryRow({
    super.key,
    required this.consumedProtein,
    required this.consumedCarbs,
    required this.consumedFats,
    required this.goalProtein,
    required this.goalCarbs,
    required this.goalFats,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: MacroCard(
            label:       'Protein',
            consumed:    consumedProtein,
            goal:        goalProtein,
            accentColor: const Color(0xFF5C6BC0),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: MacroCard(
            label:       'Carbs',
            consumed:    consumedCarbs,
            goal:        goalCarbs,
            accentColor: const Color(0xFFFF8A65),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: MacroCard(
            label:       'Fat',
            consumed:    consumedFats,
            goal:        goalFats,
            accentColor: const Color(0xFF26A69A),
          ),
        ),
      ],
    );
  }
}

// ─── MacroCard ────────────────────────────────────────────────────────────────
// Exported so Nutrition screen can use individual cards if needed.

class MacroCard extends StatelessWidget {
  final String label;
  final double consumed;
  final double goal;
  final Color accentColor;

  const MacroCard({
    super.key,
    required this.label,
    required this.consumed,
    required this.goal,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final isOver    = consumed > goal;
    final progress  = goal > 0 ? (consumed / goal).clamp(0.0, 1.0) : 0.0;
    final remaining = (goal - consumed).abs();
    final barColor  = isOver ? const Color(0xFFEF5350) : accentColor;
    final pct       = goal > 0 ? (consumed / goal * 100).clamp(0.0, 999.0) : 0.0;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF8A8A8E),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${consumed.toStringAsFixed(0)}g',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1C1C1E),
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '/ ${goal.toStringAsFixed(0)}g  ·  ${pct.toStringAsFixed(0)}%',
            style: const TextStyle(
              fontSize: 10,
              color: Color(0xFFAEAEB2),
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: const Color(0xFFF2F2F7),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
              minHeight: 4,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            isOver
                ? '${remaining.toStringAsFixed(0)}g over'
                : '${remaining.toStringAsFixed(0)}g left',
            style: TextStyle(
              color: isOver ? const Color(0xFFEF5350) : const Color(0xFFAEAEB2),
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
