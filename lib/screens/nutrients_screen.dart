// lib/screens/nutrients_screen.dart
//
// Everything beyond the four main numbers, for the day in view.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/meal_log_provider.dart';
import '../services/day_aggregation.dart';
import '../theme/app_theme.dart';
import '../utils/formatting.dart';
import '../widgets/nutrient_list.dart';

class NutrientsScreen extends StatelessWidget {
  const NutrientsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final log = context.watch<MealLogProvider>();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Nutrients · ${formatDay(log.activeDay, log.today)}'),
      ),
      body: log.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Log some food to see its nutrients here.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: _MacroSplit(day: log.day),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: NutrientList(
                      items: log.meals.map((m) => m.allNutrients),
                      explainGaps: true,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Totals count only foods that report a nutrient, so the '
                    'real amount can be higher.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Where the day's calories came from.
class _MacroSplit extends StatelessWidget {
  final DayAggregation day;

  const _MacroSplit({required this.day});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = MacroColors.of(context);
    final parts = <(String, double, Color)>[
      ('Protein', day.actualProteinPct, colors.protein),
      ('Carbs', day.actualCarbsPct, colors.carbs),
      ('Fat', day.actualFatsPct, colors.fat),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Calories by macro', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 16,
              child: Row(
                spacing: 2,
                children: [
                  for (final (_, percent, color) in parts)
                    if (percent >= 0.5)
                      Expanded(
                        flex: (percent * 10).round(),
                        child: ColoredBox(
                          color: color,
                          child: const SizedBox.expand(),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 20,
          runSpacing: 6,
          children: [
            for (final (label, percent, color) in parts)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(child: Text('$label ${percent.round()}%')),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
