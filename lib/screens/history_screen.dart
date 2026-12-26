// lib/screens/history_screen.dart

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/diary_date.dart';
import '../models/meal_entry.dart';
import '../providers/goals_provider.dart';
import '../providers/meal_log_provider.dart';
import '../services/day_aggregation.dart';
import '../utils/food_rating.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final history = context.watch<MealLogProvider>().getHistory();
    final goals = context.watch<GoalsProvider>();

    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF2F2F7),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'History',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: history.isEmpty
          ? const _EmptyHistory()
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 104),
              itemCount: history.length,
              itemBuilder: (context, index) {
                final date = history.keys.elementAt(index);
                final meals = history.values.elementAt(index);
                return _DayTile(
                  date: date,
                  aggregation: DayAggregation.from(meals),
                  calorieGoal: goals.targetCalories,
                );
              },
            ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'No history yet',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1C1C1E),
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Log some food and it will appear here.',
            style: TextStyle(fontSize: 14, color: Color(0xFF8A8A8E)),
          ),
        ],
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  final DiaryDate date;
  final DayAggregation aggregation;
  final double calorieGoal;

  const _DayTile({
    required this.date,
    required this.aggregation,
    required this.calorieGoal,
  });

  @override
  Widget build(BuildContext context) {
    final progress = calorieGoal > 0
        ? aggregation.totalCalories / calorieGoal * 100
        : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          initiallyExpanded: false,
          title: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _dateLabel(date),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1C1C1E),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${aggregation.totalCalories.toStringAsFixed(0)} kcal  '
                      'P${aggregation.totalProtein.toStringAsFixed(0)} '
                      'C${aggregation.totalCarbs.toStringAsFixed(0)} '
                      'F${aggregation.totalFats.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF8A8A8E),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              _ProgressBadge(progress: progress),
            ],
          ),
          children: aggregation.mealGroups
              .map((group) => _HistoryMealSection(group: group))
              .toList(),
        ),
      ),
    );
  }

  static String _dateLabel(DiaryDate d) {
    final today = DiaryDate.today();
    if (d == today) return 'Today';
    if (d == today.previousDay) return 'Yesterday';
    return DateFormat('EEEE, MMM d').format(d.toLocalMidnight());
  }
}

class _ProgressBadge extends StatelessWidget {
  final double progress;

  const _ProgressBadge({required this.progress});

  @override
  Widget build(BuildContext context) {
    final over = progress > 100;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: (over ? const Color(0xFFEF5350) : const Color(0xFFE8622A))
            .withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '${progress.toStringAsFixed(0)}%',
        style: TextStyle(
          color: over ? const Color(0xFFEF5350) : const Color(0xFFE8622A),
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _HistoryMealSection extends StatelessWidget {
  final MealGroupTotals group;

  const _HistoryMealSection({required this.group});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F8FA),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                MealCategory.iconFor(group.category),
                size: 16,
                color: const Color(0xFF636366),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  group.label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1C1C1E),
                  ),
                ),
              ),
              Text(
                '${group.calories.toStringAsFixed(0)} kcal  '
                'P${group.protein.toStringAsFixed(0)} '
                'C${group.carbs.toStringAsFixed(0)} '
                'F${group.fats.toStringAsFixed(0)}',
                style: const TextStyle(fontSize: 10, color: Color(0xFF8A8A8E)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (group.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Nothing logged',
                  style: TextStyle(fontSize: 11, color: Color(0xFFAEAEB2)),
                ),
              ),
            )
          else
            ...group.entries.map((meal) => _HistoryFoodRow(meal: meal)),
        ],
      ),
    );
  }
}

class _HistoryFoodRow extends StatelessWidget {
  final MealEntry meal;

  const _HistoryFoodRow({required this.meal});

  @override
  Widget build(BuildContext context) {
    final levelColor = FoodRating.colorFor(meal.processingLevel);

    return Dismissible(
      key: ValueKey(meal.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _delete(context),
      background: Container(
        margin: const EdgeInsets.only(bottom: 6),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFEF5350),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.delete_rounded, color: Colors.white, size: 18),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border(left: BorderSide(color: levelColor, width: 3)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    meal.foodName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1C1C1E),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_formatTime(meal.loggedAt)}  ${meal.grams.toStringAsFixed(0)}g  '
                    'P${meal.protein.toStringAsFixed(0)} '
                    'C${meal.carbs.toStringAsFixed(0)} '
                    'F${meal.fats.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF8A8A8E),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${meal.calories.toStringAsFixed(0)} kcal',
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF1C1C1E),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => _reLog(context),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8622A).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Re-log',
                  style: TextStyle(
                    color: Color(0xFFE8622A),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _delete(BuildContext context) {
    context.read<MealLogProvider>().deleteMeal(meal.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${meal.foodName} deleted'),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _reLog(BuildContext context) {
    context.read<MealLogProvider>().reLogMeal(meal);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${meal.foodName} re-logged to today'),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  static String _formatTime(DateTime dt) {
    final h = dt.hour;
    final m = dt.minute.toString().padLeft(2, '0');
    final period = h >= 12 ? 'PM' : 'AM';
    final hour = h > 12 ? h - 12 : (h == 0 ? 12 : h);
    return '$hour:$m $period';
  }
}
