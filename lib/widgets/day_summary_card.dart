// lib/widgets/day_summary_card.dart
//
// The day at a glance: calories eaten against the goal, and the three macros.
// The only place on the diary these numbers appear.

import 'package:material_ui/material_ui.dart';

import '../providers/goals_provider.dart';
import '../services/day_aggregation.dart';
import '../theme/app_theme.dart';
import '../utils/formatting.dart';
import 'macro_bar.dart';

class DaySummaryCard extends StatelessWidget {
  final DayAggregation day;
  final GoalsProvider goals;
  final VoidCallback onTap;

  const DaySummaryCard({
    super.key,
    required this.day,
    required this.goals,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final macros = MacroColors.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final remaining = goals.targetCalories - day.totalCalories;
    // Stated as a fact in the ordinary text colour. Going over is not an
    // error, and the app does not scold.
    final remainingText = remaining >= 0
        ? '${formatWhole(remaining)} left'
        : '${formatWhole(-remaining)} over';

    final bars = <Widget>[
      MacroBar(
        label: 'Protein',
        amount: day.totalProtein,
        target: goals.targetProtein,
        color: macros.protein,
      ),
      MacroBar(
        label: 'Carbs',
        amount: day.totalCarbs,
        target: goals.targetCarbs,
        color: macros.carbs,
      ),
      MacroBar(
        label: 'Fat',
        amount: day.totalFats,
        target: goals.targetFats,
        color: macros.fat,
      ),
    ];
    // Three columns stop fitting once text is enlarged.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MergeSemantics(
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 12,
                    children: [
                      Text.rich(
                        TextSpan(
                          text: formatWhole(day.totalCalories),
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          children: [
                            TextSpan(
                              text:
                                  ' / ${formatWhole(goals.targetCalories)} kcal',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          remainingText,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ProgressBar(
                progress: goals.targetCalories > 0
                    ? day.totalCalories / goals.targetCalories
                    : 0,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 20),
              if (stacked)
                for (final bar in bars)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: bar,
                  )
              else
                Row(
                  children: [
                    for (var i = 0; i < bars.length; i++) ...[
                      if (i > 0) const SizedBox(width: 16),
                      Expanded(child: bars[i]),
                    ],
                  ],
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      'All nutrients',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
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
