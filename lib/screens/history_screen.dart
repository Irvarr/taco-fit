// lib/screens/history_screen.dart
//
// The last week, and every logged day. Tapping a day opens it in the diary,
// which is the one place entries are shown and changed.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/diary_date.dart';
import '../models/meal_entry.dart';
import '../providers/goals_provider.dart';
import '../providers/meal_log_provider.dart';
import '../services/logging_stats.dart';
import '../utils/formatting.dart';
import '../widgets/week_chart.dart';

class HistoryScreen extends StatelessWidget {
  final Widget settingsButton;

  /// Shows a day in the diary tab.
  final ValueChanged<DiaryDate> onOpenDay;

  const HistoryScreen({
    super.key,
    required this.settingsButton,
    required this.onOpenDay,
  });

  @override
  Widget build(BuildContext context) {
    final log = context.watch<MealLogProvider>();
    final goal = context.watch<GoalsProvider>().targetCalories;
    final today = log.today;
    final history = log.history;
    final days = history.keys.toList();

    return Scaffold(
      appBar: AppBar(title: const Text('History'), actions: [settingsButton]),
      body: days.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Days you log appear here.'),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              // Built lazily: a few years of logging is a thousand rows.
              itemCount: days.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _WeekCard(
                      stats: LoggingStats.from(history, today),
                      goal: goal,
                      onOpenDay: onOpenDay,
                    ),
                  );
                }
                final day = days[i - 1];
                return _DayRow(
                  day: day,
                  today: today,
                  entries: history[day]!,
                  onTap: () => onOpenDay(day),
                );
              },
            ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  final LoggingStats stats;
  final double goal;
  final ValueChanged<DiaryDate> onOpenDay;

  const _WeekCard({
    required this.stats,
    required this.goal,
    required this.onOpenDay,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final average = stats.averageCalories;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Last 7 days', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 28,
              runSpacing: 12,
              children: [
                _Stat(value: '${stats.daysLogged} of 7', label: 'days logged'),
                if (stats.streak > 1)
                  _Stat(value: '${stats.streak}', label: 'days in a row'),
                if (average != null)
                  _Stat(value: formatWhole(average), label: 'kcal on average'),
              ],
            ),
            const SizedBox(height: 20),
            WeekChart(week: stats.week, goal: goal, onDayTap: onOpenDay),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;

  const _Stat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  final DiaryDate day;
  final DiaryDate today;
  final List<MealEntry> entries;
  final VoidCallback onTap;

  const _DayRow({
    required this.day,
    required this.today,
    required this.entries,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final calories = entries.fold<double>(0, (sum, e) => sum + e.calories);
    final protein = entries.fold<double>(0, (sum, e) => sum + e.protein);
    final carbs = entries.fold<double>(0, (sum, e) => sum + e.carbs);
    final fat = entries.fold<double>(0, (sum, e) => sum + e.fats);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ListTile(
          onTap: onTap,
          title: Text(formatDay(day, today)),
          subtitle: Text(
            'Protein\u00A0${formatWhole(protein)} · '
            'Carbs\u00A0${formatWhole(carbs)} · '
            'Fat\u00A0${formatWhole(fat)}\u00A0g',
          ),
          trailing: Text(
            '${formatWhole(calories)} kcal',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
    );
  }
}
