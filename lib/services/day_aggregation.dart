// lib/services/day_aggregation.dart
//
// Pure computation layer — no Flutter, no Hive, no providers.
// Takes a list of MealEntry and produces all derived values needed by
// Home, History, and Nutrition screens.
//
// Usage:
//   final agg = DayAggregation.from(mealLogProvider.todaysMeals);

import '../models/meal_entry.dart';

// ─── MealGroupTotals ─────────────────────────────────────────────────────────

class MealGroupTotals {
  final String category;
  final List<MealEntry> entries;
  final double calories;
  final double protein;
  final double carbs;
  final double fats;

  const MealGroupTotals({
    required this.category,
    required this.entries,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
  });

  bool get isEmpty => entries.isEmpty;

  String get label => _labels[category] ?? 'Other';
  static const _labels = {
    MealCategory.breakfast: 'Breakfast',
    MealCategory.lunch:     'Lunch',
    MealCategory.dinner:    'Dinner',
    MealCategory.snack:     'Snacks',
  };

  static MealGroupTotals _fromEntries(String category, List<MealEntry> entries) {
    double cal = 0, pro = 0, carb = 0, fat = 0;
    for (final e in entries) {
      cal  += e.calories;
      pro  += e.protein;
      carb += e.carbs;
      fat  += e.fats;
    }
    return MealGroupTotals(
      category: category,
      entries:  entries,
      calories: cal,
      protein:  pro,
      carbs:    carb,
      fats:     fat,
    );
  }
}

// ─── DayAggregation ──────────────────────────────────────────────────────────

class DayAggregation {
  final List<MealEntry> allEntries;

  final double totalCalories;
  final double totalProtein;
  final double totalCarbs;
  final double totalFats;

  /// Groups in display order: breakfast, lunch, dinner, snack.
  final List<MealGroupTotals> mealGroups;

  const DayAggregation({
    required this.allEntries,
    required this.totalCalories,
    required this.totalProtein,
    required this.totalCarbs,
    required this.totalFats,
    required this.mealGroups,
  });

  static final DayAggregation empty = DayAggregation(
    allEntries:    [],
    totalCalories: 0,
    totalProtein:  0,
    totalCarbs:    0,
    totalFats:     0,
    mealGroups:    MealCategory.all
        .map((c) => MealGroupTotals._fromEntries(c, []))
        .toList(),
  );

  factory DayAggregation.from(List<MealEntry> entries) {
    if (entries.isEmpty) return empty;

    // Group by category (null → snack fallback).
    final grouped = <String, List<MealEntry>>{};
    for (final cat in MealCategory.all) {
      grouped[cat] = [];
    }
    for (final e in entries) {
      final cat = e.category ?? MealCategory.snack;
      grouped.putIfAbsent(cat, () => []).add(e);
    }

    double cal = 0, pro = 0, carb = 0, fat = 0;
    for (final e in entries) {
      cal  += e.calories;
      pro  += e.protein;
      carb += e.carbs;
      fat  += e.fats;
    }

    final groups = MealCategory.all
        .map((c) => MealGroupTotals._fromEntries(c, grouped[c]!))
        .toList();

    return DayAggregation(
      allEntries:    entries,
      totalCalories: cal,
      totalProtein:  pro,
      totalCarbs:    carb,
      totalFats:     fat,
      mealGroups:    groups,
    );
  }

  // ─── Actual macro split (kcal contribution %) ─────────────────────────────

  double get _macroCals => totalProtein * 4 + totalCarbs * 4 + totalFats * 9;

  double get actualProteinPct =>
      _macroCals > 0 ? (totalProtein * 4 / _macroCals * 100) : 0;

  double get actualCarbsPct =>
      _macroCals > 0 ? (totalCarbs * 4 / _macroCals * 100) : 0;

  double get actualFatsPct =>
      _macroCals > 0 ? (totalFats * 9 / _macroCals * 100) : 0;

  // ─── Convenience ──────────────────────────────────────────────────────────

  bool get isEmpty => allEntries.isEmpty;

  MealGroupTotals groupFor(String category) =>
      mealGroups.firstWhere((g) => g.category == category,
          orElse: () => MealGroupTotals._fromEntries(category, []));
}
