// lib/screens/home_screen.dart

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/goals_provider.dart';
import '../providers/meal_log_provider.dart';
import '../widgets/circular_calorie_progress.dart';
import '../widgets/macro_summary_row.dart';
import '../widgets/meal_section_card.dart';
import 'log_meal_screen.dart';
import 'nutrition_screen.dart';

// ─── Screen root ─────────────────────────────────────────────────────────────

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _HomeHeader(),
            Expanded(child: _HomeBody()),
          ],
        ),
      ),
    );
  }
}

// ─── Body ─────────────────────────────────────────────────────────────────────

class _HomeBody extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final mealLog = context.watch<MealLogProvider>();
    final goals = context.watch<GoalsProvider>();
    final agg = mealLog.dayAggregation;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
      children: [
        // ── Calorie summary (dark card, circular progress) ──
        _CalorieCard(
          consumed: agg.totalCalories,
          goal: goals.targetCalories,
          remaining: goals.remainingCalories(agg.totalCalories),
          isOver: goals.isOverCalories(agg.totalCalories),
          onNutritionTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const NutritionScreen())),
        ),
        const SizedBox(height: 12),

        // ── Macro summary row ──
        MacroSummaryRow(
          consumedProtein: agg.totalProtein,
          consumedCarbs: agg.totalCarbs,
          consumedFats: agg.totalFats,
          goalProtein: goals.targetProtein,
          goalCarbs: goals.targetCarbs,
          goalFats: goals.targetFats,
        ),
        const SizedBox(height: 24),

        // ── Meal sections ──
        const Text(
          "Today's Food",
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1C1C1E),
          ),
        ),
        const SizedBox(height: 12),

        ...agg.mealGroups.map(
          (group) => MealSectionCard(
            group: group,
            onDelete: (id) {
              context.read<MealLogProvider>().deleteMeal(id);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: const Text('Entry removed'),
                    behavior: SnackBarBehavior.floating,
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
            },
            onAddFood: (category) => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => LogMealScreen(initialCategory: category),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Header ──────────────────────────────────────────────────────────────────

class _HomeHeader extends StatelessWidget {
  const _HomeHeader();

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final greeting = _greetingFor(now.hour);
    final dateLabel = DateFormat('EEEE, MMMM d').format(now);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  greeting,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1C1C1E),
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  dateLabel,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF8A8A8E),
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _greetingFor(int hour) {
    if (hour < 12) return 'Good morning 🌮';
    if (hour < 17) return 'Good afternoon 🌮';
    return 'Good evening 🌮';
  }
}

// ─── Calorie card with circular progress ─────────────────────────────────────

class _CalorieCard extends StatelessWidget {
  final double consumed;
  final double goal;
  final double remaining;
  final bool isOver;
  final VoidCallback onNutritionTap;

  const _CalorieCard({
    required this.consumed,
    required this.goal,
    required this.remaining,
    required this.isOver,
    required this.onNutritionTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          // ── Left: circular progress ──
          CircularCalorieProgress(consumed: consumed, goal: goal, size: 130),

          const SizedBox(width: 20),

          // ── Right: stats ──
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StatLine(
                  label: 'Goal',
                  value: '${goal.toStringAsFixed(0)} kcal',
                  color: const Color(0xFF8A8A8E),
                ),
                const SizedBox(height: 8),
                _StatLine(
                  label: isOver ? 'Over by' : 'Remaining',
                  value: '${remaining.abs().toStringAsFixed(0)} kcal',
                  color: isOver
                      ? const Color(0xFFEF5350)
                      : const Color(0xFF43A047),
                ),
                const SizedBox(height: 16),
                // Nutrition entry point
                GestureDetector(
                  onTap: onNutritionTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2C2C2E),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.pie_chart_outline_rounded,
                          size: 14,
                          color: Color(0xFFE8622A),
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Nutrition',
                          style: TextStyle(
                            color: Color(0xFFE8622A),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(width: 3),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 14,
                          color: Color(0xFFE8622A),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatLine extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatLine({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF636366),
            fontSize: 11,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
