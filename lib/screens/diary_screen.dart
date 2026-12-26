// lib/screens/diary_screen.dart
//
// One day of food. This is the home screen, and it shows any day: everything
// added from here lands on the day in view.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/diary_date.dart';
import '../models/meal_entry.dart';
import '../providers/goals_provider.dart';
import '../providers/meal_log_provider.dart';
import '../utils/formatting.dart';
import '../widgets/day_summary_card.dart';
import '../widgets/feedback.dart';
import '../widgets/meal_group_card.dart';
import 'add_food_screen.dart';
import 'food_detail_screen.dart';
import 'nutrients_screen.dart';
import 'quick_add_screen.dart';

class DiaryScreen extends StatelessWidget {
  /// Opens settings; supplied by the shell so every tab shares it.
  final Widget settingsButton;

  /// Switches to the Goals tab.
  final VoidCallback onOpenGoals;

  const DiaryScreen({
    super.key,
    required this.settingsButton,
    required this.onOpenGoals,
  });

  @override
  Widget build(BuildContext context) {
    final log = context.watch<MealLogProvider>();
    final goals = context.watch<GoalsProvider>();
    final previousDay = log.activeDay.previousDay;
    final previous = log.history[previousDay] ?? const <MealEntry>[];

    return Scaffold(
      appBar: AppBar(
        title: _DayTitle(day: log.activeDay, today: log.today),
        actions: [settingsButton],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _add(context, MealCategory.defaultForNow()),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Log food'),
      ),
      body: ListView(
        // Room for the button, so it never covers the last meal.
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          _DaySwitcher(log: log),
          const SizedBox(height: 8),
          if (!goals.reviewed) ...[
            _GoalsPrompt(goals: goals, onOpenGoals: onOpenGoals),
            const SizedBox(height: 12),
          ],
          DaySummaryCard(
            day: log.day,
            goals: goals,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const NutrientsScreen()),
            ),
          ),
          for (final group in log.day.mealGroups) ...[
            const SizedBox(height: 12),
            MealGroupCard(
              group: group,
              previousCount: _of(previous, group.category).length,
              onAdd: () => _add(context, group.category),
              onCopyPrevious: () => _copy(
                context,
                _of(previous, group.category),
                to: log.activeDay,
              ),
              onCopyTo: () => _copyToAnotherDay(context, group.entries),
              onOpen: (entry) => _open(context, entry),
              onDelete: (entry) => deleteWithUndo(context, entry),
            ),
          ],
        ],
      ),
    );
  }

  static List<MealEntry> _of(List<MealEntry> entries, String category) => [
    for (final e in entries.reversed)
      if ((e.category ?? MealCategory.snack) == category) e,
  ];

  void _add(BuildContext context, String category) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddFoodScreen(category: category),
      ),
    );
  }

  void _open(BuildContext context, MealEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => entry.isQuickAdd || entry.grams <= 0
            ? QuickAddScreen.edit(entry)
            : FoodDetailScreen.edit(entry),
      ),
    );
  }

  Future<void> _copyToAnotherDay(
    BuildContext context,
    List<MealEntry> entries,
  ) async {
    final log = context.read<MealLogProvider>();
    final day = await _pickDay(context, log);
    if (day == null || !context.mounted) return;
    await _copy(context, entries, to: day);
  }

  Future<void> _copy(
    BuildContext context,
    List<MealEntry> entries, {
    required DiaryDate to,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final log = context.read<MealLogProvider>();
    var copies = const <MealEntry>[];
    final saved = await tryWrite(messenger, () async {
      copies = await log.copyEntries(entries, to: to);
    });
    if (!saved) return;
    final count = copies.length;
    showMessage(
      messenger,
      'Copied $count ${count == 1 ? 'food' : 'foods'} to '
      '${formatDay(to, log.today).toLowerCase() == 'today' ? 'today' : formatDate(to, log.today)}',
      onUndo: () =>
          tryWrite(messenger, () => log.deleteMeals(copies.map((e) => e.id))),
    );
  }
}

/// Deletes [entry] and offers to bring it back. Shared with the edit screen.
Future<bool> deleteWithUndo(BuildContext context, MealEntry entry) async {
  final messenger = ScaffoldMessenger.of(context);
  final log = context.read<MealLogProvider>();
  final deleted = await tryWrite(
    messenger,
    () => log.deleteMeal(entry.id),
    failure: 'Could not delete. Please try again.',
  );
  if (deleted) {
    showMessage(
      messenger,
      'Deleted ${entry.foodName}',
      onUndo: () => tryWrite(messenger, () => log.restoreMeal(entry)),
    );
  }
  return deleted;
}

Future<DiaryDate?> _pickDay(BuildContext context, MealLogProvider log) async {
  final picked = await showDatePicker(
    context: context,
    initialDate: log.activeDay.toLocalMidnight(),
    firstDate: DateTime(2020),
    lastDate: log.today.toLocalMidnight(),
  );
  return picked == null ? null : DiaryDate.fromDateTime(picked);
}

class _DayTitle extends StatelessWidget {
  final DiaryDate day;
  final DiaryDate today;

  const _DayTitle({required this.day, required this.today});

  @override
  Widget build(BuildContext context) {
    final isTuesday =
        day == today && day.toLocalMidnight().weekday == DateTime.tuesday;
    return Text(isTuesday ? 'Taco Tuesday' : formatDay(day, today));
  }
}

class _DaySwitcher extends StatelessWidget {
  final MealLogProvider log;

  const _DaySwitcher({required this.log});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous day',
          onPressed: () => log.setActiveDay(log.activeDay.previousDay),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: TextButton.icon(
            onPressed: () async {
              final day = await _pickDay(context, log);
              if (day != null) log.setActiveDay(day);
            },
            icon: const Icon(Icons.calendar_today_rounded, size: 18),
            label: Text(formatDate(log.activeDay, log.today)),
          ),
        ),
        if (!log.isViewingToday)
          TextButton(onPressed: log.goToToday, child: const Text('Today')),
        IconButton(
          tooltip: 'Next day',
          onPressed: log.isViewingToday
              ? null
              : () => log.setActiveDay(log.activeDay.nextDay),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Shown until the user has seen their goals once. The starting numbers are
/// only defaults, and everything on this screen is measured against them.
class _GoalsPrompt extends StatelessWidget {
  final GoalsProvider goals;
  final VoidCallback onOpenGoals;

  const _GoalsPrompt({required this.goals, required this.onOpenGoals});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You are starting with a goal of '
              '${formatWhole(goals.targetCalories)} kcal a day. '
              'Change it to suit you.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: goals.markReviewed,
                  child: const Text('Keep it'),
                ),
                TextButton(
                  onPressed: () {
                    goals.markReviewed();
                    onOpenGoals();
                  },
                  child: const Text('Set my goals'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
