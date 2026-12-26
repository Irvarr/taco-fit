// lib/screens/nutrition_screen.dart

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/diary_date.dart';
import '../models/meal_entry.dart';
import '../providers/goals_provider.dart';
import '../providers/meal_log_provider.dart';
import '../services/day_aggregation.dart';
import '../widgets/circular_calorie_progress.dart';
import '../widgets/macro_summary_row.dart';
import '../widgets/nutrient_row.dart';
import 'log_meal_screen.dart';

class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});

  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<MealLogProvider>().resetToToday();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: const Color(0xFFF2F2F7),
        appBar: AppBar(
          backgroundColor: const Color(0xFFF2F2F7),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'Nutrition',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          bottom: const TabBar(
            labelColor: Color(0xFFE8622A),
            unselectedLabelColor: Color(0xFF8A8A8E),
            indicatorColor: Color(0xFFE8622A),
            indicatorSize: TabBarIndicatorSize.label,
            labelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            unselectedLabelStyle: TextStyle(
              fontWeight: FontWeight.w400,
              fontSize: 13,
            ),
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Calories'),
              Tab(text: 'Macros'),
              Tab(text: 'Nutrients'),
            ],
          ),
        ),
        body: const Column(
          children: [
            _DateToggle(),
            Expanded(
              child: TabBarView(
                children: [
                  _OverviewTab(),
                  _CaloriesTab(),
                  _MacrosTab(),
                  _NutrientsTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateToggle extends StatelessWidget {
  const _DateToggle();

  @override
  Widget build(BuildContext context) {
    final mealLog = context.watch<MealLogProvider>();
    final activeDay = mealLog.activeDay;
    final today = DiaryDate.today();
    final canGoForward = activeDay.isBefore(today);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: () => mealLog.setActiveDay(activeDay.previousDay),
              icon: const Icon(Icons.chevron_left_rounded),
              tooltip: 'Previous day',
            ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    _dateLabel(activeDay),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1C1C1E),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    DateFormat('MMM d, yyyy')
                        .format(activeDay.toLocalMidnight()),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF8A8A8E),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: canGoForward
                  ? () => mealLog.setActiveDay(activeDay.nextDay)
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
              tooltip: 'Next day',
            ),
            TextButton(
              onPressed: mealLog.isViewingToday ? null : mealLog.resetToToday,
              child: const Text('Today'),
            ),
          ],
        ),
      ),
    );
  }

  static String _dateLabel(DiaryDate date) {
    final today = DiaryDate.today();
    if (date == today) return 'Today';
    if (date == today.previousDay) return 'Yesterday';
    return DateFormat('EEEE').format(date.toLocalMidnight());
  }
}

class _NutritionData {
  final DayAggregation agg;
  final GoalsProvider goals;

  const _NutritionData(this.agg, this.goals);

  static _NutritionData of(BuildContext context) {
    return _NutritionData(
      context.watch<MealLogProvider>().dayAggregation,
      context.watch<GoalsProvider>(),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab();

  @override
  Widget build(BuildContext context) {
    final d = _NutritionData.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 104),
      children: [
        _SectionCard(
          child: Row(
            children: [
              CircularCalorieProgress(
                consumed: d.agg.totalCalories,
                goal: d.goals.targetCalories,
                size: 120,
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _OverviewStat(
                      'Consumed',
                      '${d.agg.totalCalories.toStringAsFixed(0)} kcal',
                    ),
                    const SizedBox(height: 8),
                    _OverviewStat(
                      'Goal',
                      '${d.goals.targetCalories.toStringAsFixed(0)} kcal',
                    ),
                    const SizedBox(height: 8),
                    _OverviewStat(
                      d.goals.isOverCalories(d.agg.totalCalories)
                          ? 'Over'
                          : 'Remaining',
                      '${d.goals.remainingCalories(d.agg.totalCalories).abs().toStringAsFixed(0)} kcal',
                      valueColor: d.goals.isOverCalories(d.agg.totalCalories)
                          ? const Color(0xFFEF5350)
                          : const Color(0xFF43A047),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const _SectionHeader('Macro Summary'),
        const SizedBox(height: 8),
        MacroSummaryRow(
          consumedProtein: d.agg.totalProtein,
          consumedCarbs: d.agg.totalCarbs,
          consumedFats: d.agg.totalFats,
          goalProtein: d.goals.targetProtein,
          goalCarbs: d.goals.targetCarbs,
          goalFats: d.goals.targetFats,
        ),
        const SizedBox(height: 16),
        const _SectionHeader('Meal Totals'),
        const SizedBox(height: 8),
        ...d.agg.mealGroups.map((g) => _MealTotalRow(group: g)),
      ],
    );
  }
}

class _CaloriesTab extends StatelessWidget {
  const _CaloriesTab();

  @override
  Widget build(BuildContext context) {
    final d = _NutritionData.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 104),
      children: [
        _SectionCard(
          child: Column(
            children: [
              _ValueRow(
                'Daily total',
                '${d.agg.totalCalories.toStringAsFixed(0)} kcal',
                bold: true,
              ),
              const Divider(height: 20, color: Color(0xFFF2F2F7)),
              _ValueRow(
                'Goal',
                '${d.goals.targetCalories.toStringAsFixed(0)} kcal',
              ),
              const SizedBox(height: 6),
              _ValueRow(
                d.goals.isOverCalories(d.agg.totalCalories)
                    ? 'Over by'
                    : 'Remaining',
                '${d.goals.remainingCalories(d.agg.totalCalories).abs().toStringAsFixed(0)} kcal',
                valueColor: d.goals.isOverCalories(d.agg.totalCalories)
                    ? const Color(0xFFEF5350)
                    : const Color(0xFF43A047),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const _SectionHeader('Calories by Meal'),
        const SizedBox(height: 8),
        ...d.agg.mealGroups.map(
          (g) => _MealCalBar(group: g, maxCals: d.goals.targetCalories),
        ),
        const SizedBox(height: 8),
        _LogFoodButton(
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const LogMealScreen())),
        ),
      ],
    );
  }
}

class _MacrosTab extends StatelessWidget {
  const _MacrosTab();

  @override
  Widget build(BuildContext context) {
    final d = _NutritionData.of(context);
    final aP = d.agg.actualProteinPct;
    final aC = d.agg.actualCarbsPct;
    final aF = d.agg.actualFatsPct;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 104),
      children: [
        _SectionCard(
          child: Row(
            children: [
              _MacroPie(proteinPct: aP, carbsPct: aC, fatsPct: aF, size: 112),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  children: [
                    _DonutLegend('Protein', aP, const Color(0xFF5C6BC0)),
                    const SizedBox(height: 6),
                    _DonutLegend('Carbs', aC, const Color(0xFFFF8A65)),
                    const SizedBox(height: 6),
                    _DonutLegend('Fat', aF, const Color(0xFF26A69A)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const _SectionHeader('Daily Totals vs Goals'),
        const SizedBox(height: 8),
        _SectionCard(
          child: Column(
            children: [
              _MacroCompareRow(
                label: 'Protein',
                consumed: d.agg.totalProtein,
                goal: d.goals.targetProtein,
                actualPct: aP,
                goalPct: d.goals.goalProteinPct,
                accentColor: const Color(0xFF5C6BC0),
              ),
              const Divider(height: 20, color: Color(0xFFF2F2F7)),
              _MacroCompareRow(
                label: 'Carbs',
                consumed: d.agg.totalCarbs,
                goal: d.goals.targetCarbs,
                actualPct: aC,
                goalPct: d.goals.goalCarbsPct,
                accentColor: const Color(0xFFFF8A65),
              ),
              const Divider(height: 20, color: Color(0xFFF2F2F7)),
              _MacroCompareRow(
                label: 'Fat',
                consumed: d.agg.totalFats,
                goal: d.goals.targetFats,
                actualPct: aF,
                goalPct: d.goals.goalFatsPct,
                accentColor: const Color(0xFF26A69A),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const _SectionHeader('Macros by Meal'),
        const SizedBox(height: 8),
        ...d.agg.mealGroups.map((g) => _MealMacroCard(group: g)),
      ],
    );
  }
}

class _NutrientsTab extends StatelessWidget {
  const _NutrientsTab();

  @override
  Widget build(BuildContext context) {
    final d = _NutritionData.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 104),
      children: [
        const _SectionHeader('Daily Nutrients'),
        const SizedBox(height: 8),
        _SectionCard(
          child: Column(
            children: [
              NutrientRow(
                label: 'Calories',
                value: d.agg.totalCalories,
                unit: 'kcal',
                goal: d.goals.targetCalories,
                accentColor: const Color(0xFFE8622A),
              ),
              NutrientRow(
                label: 'Protein',
                value: d.agg.totalProtein,
                goal: d.goals.targetProtein,
                accentColor: const Color(0xFF5C6BC0),
              ),
              NutrientRow(
                label: 'Carbohydrates',
                value: d.agg.totalCarbs,
                goal: d.goals.targetCarbs,
                accentColor: const Color(0xFFFF8A65),
              ),
              NutrientRow(
                label: 'Fat',
                value: d.agg.totalFats,
                goal: d.goals.targetFats,
                accentColor: const Color(0xFF26A69A),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const _SectionHeader('Nutrients by Meal'),
        const SizedBox(height: 8),
        ...d.agg.mealGroups.map((g) => _MealNutrientCard(group: g)),
      ],
    );
  }
}

class _OverviewStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _OverviewStat(this.label, this.value, {this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: Color(0xFF8A8A8E),
            fontWeight: FontWeight.w400,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: valueColor ?? const Color(0xFF1C1C1E),
          ),
        ),
      ],
    );
  }
}

class _MealTotalRow extends StatelessWidget {
  final MealGroupTotals group;

  const _MealTotalRow({required this.group});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            MealCategory.iconFor(group.category),
            size: 16,
            color: const Color(0xFF636366),
          ),
          const SizedBox(width: 8),
          Text(
            group.label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1C1C1E),
            ),
          ),
          const Spacer(),
          Text(
            '${group.calories.toStringAsFixed(0)} kcal  '
            'P${group.protein.toStringAsFixed(0)} '
            'C${group.carbs.toStringAsFixed(0)} '
            'F${group.fats.toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 11, color: Color(0xFF8A8A8E)),
          ),
        ],
      ),
    );
  }
}

class _MealCalBar extends StatelessWidget {
  final MealGroupTotals group;
  final double maxCals;

  const _MealCalBar({required this.group, required this.maxCals});

  @override
  Widget build(BuildContext context) {
    final fraction = maxCals > 0
        ? (group.calories / maxCals).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                group.label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1C1C1E),
                ),
              ),
              const Spacer(),
              Text(
                '${group.calories.toStringAsFixed(0)} kcal',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF636366),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fraction,
              backgroundColor: const Color(0xFFF2F2F7),
              valueColor: const AlwaysStoppedAnimation(Color(0xFFE8622A)),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }
}

class _MealMacroCard extends StatelessWidget {
  final MealGroupTotals group;

  const _MealMacroCard({required this.group});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ValueRow(
            group.label,
            '${group.calories.toStringAsFixed(0)} kcal',
            bold: true,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _MacroChip('P', group.protein, const Color(0xFF5C6BC0)),
              const SizedBox(width: 8),
              _MacroChip('C', group.carbs, const Color(0xFFFF8A65)),
              const SizedBox(width: 8),
              _MacroChip('F', group.fats, const Color(0xFF26A69A)),
            ],
          ),
        ],
      ),
    );
  }
}

class _MealNutrientCard extends StatelessWidget {
  final MealGroupTotals group;

  const _MealNutrientCard({required this.group});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1C1C1E),
            ),
          ),
          const SizedBox(height: 8),
          _ValueRow('Calories', '${group.calories.toStringAsFixed(0)} kcal'),
          _ValueRow('Protein', '${group.protein.toStringAsFixed(0)} g'),
          _ValueRow('Carbohydrates', '${group.carbs.toStringAsFixed(0)} g'),
          _ValueRow('Fat', '${group.fats.toStringAsFixed(0)} g'),
        ],
      ),
    );
  }
}

class _MacroCompareRow extends StatelessWidget {
  final String label;
  final double consumed;
  final double goal;
  final double actualPct;
  final double goalPct;
  final Color accentColor;

  const _MacroCompareRow({
    required this.label,
    required this.consumed,
    required this.goal,
    required this.actualPct,
    required this.goalPct,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final progress = goal > 0 ? (consumed / goal).clamp(0.0, 1.0) : 0.0;
    final isOver = consumed > goal;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ValueRow(
          label,
          '${consumed.toStringAsFixed(0)}g / ${goal.toStringAsFixed(0)}g',
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            backgroundColor: const Color(0xFFF2F2F7),
            valueColor: AlwaysStoppedAnimation<Color>(
              isOver ? const Color(0xFFEF5350) : accentColor,
            ),
            minHeight: 5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Actual ${actualPct.toStringAsFixed(1)}% / Goal ${goalPct.toStringAsFixed(1)}%',
          style: TextStyle(
            fontSize: 11,
            color: accentColor,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _MacroPie extends StatelessWidget {
  final double proteinPct;
  final double carbsPct;
  final double fatsPct;
  final double size;

  const _MacroPie({
    required this.proteinPct,
    required this.carbsPct,
    required this.fatsPct,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _MacroPiePainter(
          proteinPct: proteinPct,
          carbsPct: carbsPct,
          fatsPct: fatsPct,
        ),
        child: Center(
          child: Text(
            (proteinPct + carbsPct + fatsPct) > 0 ? 'Macros' : 'No data',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1C1C1E),
            ),
          ),
        ),
      ),
    );
  }
}

class _MacroPiePainter extends CustomPainter {
  final double proteinPct;
  final double carbsPct;
  final double fatsPct;

  const _MacroPiePainter({
    required this.proteinPct,
    required this.carbsPct,
    required this.fatsPct,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    final total = proteinPct + carbsPct + fatsPct;

    if (total <= 0) {
      paint.color = const Color(0xFFE5E5EA);
      canvas.drawArc(rect.deflate(7), -math.pi / 2, math.pi * 2, false, paint);
      return;
    }

    var start = -math.pi / 2;
    for (final segment in [
      (proteinPct, const Color(0xFF5C6BC0)),
      (carbsPct, const Color(0xFFFF8A65)),
      (fatsPct, const Color(0xFF26A69A)),
    ]) {
      final sweep = math.pi * 2 * (segment.$1 / total);
      paint.color = segment.$2;
      canvas.drawArc(rect.deflate(7), start, sweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _MacroPiePainter oldDelegate) {
    return oldDelegate.proteinPct != proteinPct ||
        oldDelegate.carbsPct != carbsPct ||
        oldDelegate.fatsPct != fatsPct;
  }
}

class _DonutLegend extends StatelessWidget {
  final String label;
  final double pct;
  final Color color;

  const _DonutLegend(this.label, this.pct, this.color);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF636366)),
        ),
        const Spacer(),
        Text(
          '${pct.toStringAsFixed(1)}%',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1C1C1E),
          ),
        ),
      ],
    );
  }
}

class _MacroChip extends StatelessWidget {
  final String label;
  final double value;
  final Color color;

  const _MacroChip(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '$label ${value.toStringAsFixed(0)}g',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  const _ValueRow(this.label, this.value, {this.bold = false, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: bold ? const Color(0xFF1C1C1E) : const Color(0xFF636366),
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
              color: valueColor ?? const Color(0xFF1C1C1E),
            ),
          ),
        ],
      ),
    );
  }
}

class _LogFoodButton extends StatelessWidget {
  final VoidCallback onTap;

  const _LogFoodButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFE8622A).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_rounded, size: 18, color: Color(0xFFE8622A)),
            SizedBox(width: 5),
            Text(
              'Log Food',
              style: TextStyle(
                color: Color(0xFFE8622A),
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final Widget child;

  const _SectionCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;

  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Color(0xFF8A8A8E),
        letterSpacing: 0.3,
      ),
    );
  }
}
