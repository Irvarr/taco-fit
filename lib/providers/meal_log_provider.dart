// lib/providers/meal_log_provider.dart
//
// MealLogProvider is the single source of truth for everything meal-related:
//   - Today's logged meals
//   - Today's running macro totals
//   - The "active day" concept (supports viewing past days in history)
//   - All meal CRUD (log, delete, re-log)
//
// Screens never touch MealRepository or HiveSetup directly.
// They call methods here and listen for notifyListeners().
//
// MacroTotals is defined in this file because it is tightly coupled
// to MealLogProvider and has no other consumers.

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/food.dart';
import '../models/meal_entry.dart';
import '../repositories/meal_repository.dart';
import '../services/day_aggregation.dart';

// ─── MacroTotals value object ────────────────────────────────────────────────
// Immutable snapshot of summed macros. Rebuilt on every notifyListeners().
// Using a value object (not raw fields on the provider) makes it easy to
// pass as a single argument to widgets and compare with == in tests.

class MacroTotals {
  final double calories;
  final double protein;
  final double carbs;
  final double fats;

  const MacroTotals({
    this.calories = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fats = 0,
  });

  /// Returns a zeroed-out MacroTotals — used as the initial state.
  static const MacroTotals zero = MacroTotals();

  @override
  String toString() =>
      'MacroTotals(${calories.toStringAsFixed(0)} kcal | P:${protein.toStringAsFixed(1)}g C:${carbs.toStringAsFixed(1)}g F:${fats.toStringAsFixed(1)}g)';
}

// ─── MealLogProvider ─────────────────────────────────────────────────────────

class MealLogProvider extends ChangeNotifier {
  final MealRepository _repository;
  final Uuid _uuid;

  DateTime _activeDay;
  List<MealEntry> _todaysMeals = [];
  MacroTotals _totals = MacroTotals.zero;

  MealLogProvider({
    MealRepository? repository,
    Uuid? uuid,
  })  : _repository = repository ?? MealRepository(),
        _uuid = uuid ?? const Uuid(),
        _activeDay = _dateOnly(DateTime.now()) {
    // Load meals for today immediately on construction.
    _refresh();
  }

  // ─── Public getters ───────────────────────────────────────────────────────

  /// The calendar date currently being viewed/logged to.
  DateTime get activeDay => _activeDay;

  /// Whether activeDay is today's actual date.
  bool get isViewingToday =>
      _activeDay == _dateOnly(DateTime.now());

  /// Immutable list of meals for the active day, oldest → newest.
  List<MealEntry> get todaysMeals => List.unmodifiable(_todaysMeals);

  /// Running macro totals for the active day.
  MacroTotals get totals => _totals;

  /// Full day aggregation — totals + per-category breakdown + macro %.
  /// Computed on demand; cheap (single list pass).
  DayAggregation get dayAggregation => DayAggregation.from(_todaysMeals);

  /// True if no meals have been logged for the active day.
  bool get isEmpty => _todaysMeals.isEmpty;

  // ─── Meal CRUD ────────────────────────────────────────────────────────────

  /// Log a new meal from a [Food] reference, a gram weight, and a category.
  /// This is the primary entry point from the LogMealScreen.
  Future<void> logMeal(Food food, double grams, {required String category}) async {
    final entry = MealEntry(
      id: _uuid.v4(),
      foodId: food.id,
      foodName: food.name,
      grams: grams,
      calories: food.caloriesForGrams(grams),
      protein: food.proteinForGrams(grams),
      carbs: food.carbsForGrams(grams),
      fats: food.fatsForGrams(grams),
      processingLevel: food.processingLevel,
      loggedAt: DateTime.now(),
      category: category,
    );

    await _repository.addMeal(entry);
    _refresh();
  }

  /// Re-log a previously logged meal with the same food and gram weight.
  /// Used by the history screen's re-log button.
  /// Always logs to TODAY regardless of which day the original entry was on.
  Future<void> reLogMeal(MealEntry original) async {
    final entry = MealEntry(
      id: _uuid.v4(),
      foodId: original.foodId,
      foodName: original.foodName,
      grams: original.grams,
      calories: original.calories,
      protein: original.protein,
      carbs: original.carbs,
      fats: original.fats,
      processingLevel: original.processingLevel,
      loggedAt: DateTime.now(), // ← always stamps as now
      category: original.category, // preserve original category
    );

    await _repository.addMeal(entry);

    // If we were viewing a past day, snap back to today so the user sees
    // their freshly re-logged entry immediately.
    _activeDay = _dateOnly(DateTime.now());
    _refresh();
  }

  /// Delete a meal entry by its UUID.
  Future<void> deleteMeal(String id) async {
    await _repository.deleteMeal(id);
    _refresh();
  }

  // ─── Day navigation ───────────────────────────────────────────────────────

  /// Switch the active day (used by the history screen to preview a past day).
  void setActiveDay(DateTime day) {
    final dateOnly = _dateOnly(day);
    if (dateOnly == _activeDay) return;
    _activeDay = dateOnly;
    _refresh();
  }

  /// Snap back to today (e.g. on bottom nav tap to Home).
  void resetToToday() {
    _activeDay = _dateOnly(DateTime.now());
    _refresh();
  }

  // ─── History ─────────────────────────────────────────────────────────────

  /// All meals grouped by date for the HistoryScreen.
  /// Map is ordered newest date first.
  Map<DateTime, List<MealEntry>> getHistory() {
    return _repository.getMealsGroupedByDate();
  }

  // ─── Private ─────────────────────────────────────────────────────────────

  /// Reload meals from Hive for the active day and recompute totals.
  void _refresh() {
    _todaysMeals = _repository.getMealsForDate(_activeDay);
    _totals = _computeTotals(_todaysMeals);
    notifyListeners();
  }

  /// Sum macros across a list of entries.
  static MacroTotals _computeTotals(List<MealEntry> meals) {
    if (meals.isEmpty) return MacroTotals.zero;

    double cal = 0, pro = 0, carb = 0, fat = 0;
    for (final m in meals) {
      cal += m.calories;
      pro += m.protein;
      carb += m.carbs;
      fat += m.fats;
    }
    return MacroTotals(
      calories: cal,
      protein: pro,
      carbs: carb,
      fats: fat,
    );
  }

  /// Strip time from a DateTime — used as a consistent date key.
  static DateTime _dateOnly(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day);
}
