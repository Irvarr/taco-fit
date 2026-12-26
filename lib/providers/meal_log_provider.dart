// lib/providers/meal_log_provider.dart
//
// The diary: which day is on screen, what was eaten that day, and every way of
// changing it.
//
// Every write goes to the repository first and then re-reads the day, so what
// is on screen is always what is stored. Writes throw if storage fails; the
// caller tells the user, because a meal that silently was not saved is the one
// thing a diary must not do.

import 'package:flutter/foundation.dart';

import '../core/diary_date.dart';
import '../core/ids.dart';
import '../food/catalog_food.dart';
import '../food/portion.dart';
import '../models/meal_entry.dart';
import '../repositories/meal_repository.dart';
import '../services/day_aggregation.dart';

class MealLogProvider extends ChangeNotifier {
  final MealRepository _repository;
  final IdGenerator _newId;
  final DateTime Function() _now;

  DiaryDate _activeDay;
  DiaryDate _lastKnownToday;
  DayAggregation _day = DayAggregation.empty;

  // The diary indexed by day, rebuilt only when it changes, so moving between
  // days does not rescan it.
  Map<DiaryDate, List<MealEntry>>? _history;
  List<MealEntry>? _recents;

  MealLogProvider({
    MealRepository? repository,
    IdGenerator? idGenerator,
    DateTime Function()? now,
  }) : _repository = repository ?? MealRepository(),
       _newId = idGenerator ?? Ids.newId,
       _now = now ?? DateTime.now,
       _activeDay = DiaryDate.today(now?.call()),
       _lastKnownToday = DiaryDate.today(now?.call()) {
    _refresh();
  }

  // ─── State ────────────────────────────────────────────────────────────────

  DiaryDate get today => DiaryDate.today(_now());

  DiaryDate get activeDay => _activeDay;

  bool get isViewingToday => _activeDay == today;

  /// Entries for [activeDay], oldest first.
  List<MealEntry> get meals => _day.allEntries;

  /// Totals and meal groups for [activeDay].
  DayAggregation get day => _day;

  bool get isEmpty => meals.isEmpty;

  /// Every entry by day, newest day and newest entry first.
  Map<DiaryDate, List<MealEntry>> get history =>
      _history ??= _repository.getMealsGroupedByDate();

  /// The latest entry for each distinct food, newest first.
  List<MealEntry> get recents {
    final cached = _recents;
    if (cached != null) return cached;
    final seen = <String>{};
    final out = <MealEntry>[];
    for (final entry in _repository.getAllMeals()) {
      final key = entry.isQuickAdd
          ? 'quick|${entry.foodName}|${entry.calories}'
          : entry.foodId;
      if (seen.add(key)) out.add(entry);
      if (out.length == 40) break;
    }
    return _recents = List.unmodifiable(out);
  }

  // ─── Changing the diary ───────────────────────────────────────────────────

  /// Logs [portion] of [food] on [diaryDate], or on the day in view.
  Future<MealEntry> logFood(
    CatalogFood food,
    Portion portion, {
    required String category,
    DiaryDate? diaryDate,
  }) async {
    final entry = MealEntry.fromFood(
      id: _newId(),
      food: food,
      portion: portion,
      category: category,
      diaryDate: diaryDate ?? _activeDay,
      loggedAt: _now(),
    );
    await _repository.addMeal(entry);
    _changed();
    return entry;
  }

  /// Logs calories, and optionally macros, with no food behind them.
  Future<MealEntry> quickAdd({
    required String name,
    required double calories,
    double protein = 0,
    double carbs = 0,
    double fats = 0,
    required String category,
    DiaryDate? diaryDate,
  }) async {
    final entry = MealEntry(
      id: _newId(),
      foodId: MealEntry.quickAddFoodId,
      foodName: name.trim().isEmpty ? 'Quick add' : name.trim(),
      grams: 0,
      calories: calories,
      protein: protein,
      carbs: carbs,
      fats: fats,
      processingLevel: MealEntry.processingUnknown,
      loggedAt: _now(),
      category: category,
      diaryDateIso: (diaryDate ?? _activeDay).iso,
    );
    await _repository.addMeal(entry);
    _changed();
    return entry;
  }

  /// Copies [entries] onto [to], optionally into one [category]. Originals are
  /// left alone. Returns the copies, so the caller can offer to undo.
  Future<List<MealEntry>> copyEntries(
    Iterable<MealEntry> entries, {
    required DiaryDate to,
    String? category,
  }) async {
    final now = _now();
    final copies = <MealEntry>[
      for (final e in entries)
        MealEntry(
          id: _newId(),
          foodId: e.foodId,
          foodName: e.foodName,
          grams: e.grams,
          calories: e.calories,
          protein: e.protein,
          carbs: e.carbs,
          fats: e.fats,
          processingLevel: e.processingLevel,
          loggedAt: now,
          category: category ?? e.category,
          diaryDateIso: to.iso,
          nutrients: e.nutrients,
          servingQuantity: e.servingQuantity,
          servingUnit: e.servingUnit,
        ),
    ];
    await _repository.addMeals(copies);
    _changed();
    return copies;
  }

  /// Replaces a stored entry, stamping the edit.
  Future<void> updateMeal(MealEntry updated) async {
    await _repository.updateMeal(updated.copyWith(updatedAt: _now()));
    _changed();
  }

  Future<void> deleteMeal(String id) async {
    await _repository.deleteMeal(id);
    _changed();
  }

  Future<void> deleteMeals(Iterable<String> ids) async {
    for (final id in ids) {
      await _repository.deleteMeal(id);
    }
    _changed();
  }

  /// Puts back an entry exactly as it was, for undo.
  Future<void> restoreMeal(MealEntry entry) async {
    await _repository.addMeal(entry);
    _changed();
  }

  // ─── Moving between days ──────────────────────────────────────────────────

  void setActiveDay(DiaryDate day) {
    if (day == _activeDay) return;
    _activeDay = day;
    _refresh();
  }

  void goToToday() => setActiveDay(today);

  /// Call when the app comes back to the foreground. If midnight passed while
  /// today was on screen, moves on to the new day; otherwise breakfast would
  /// land on yesterday.
  void handleResume() {
    final now = today;
    if (now == _lastKnownToday) return;
    final wasViewingToday = _activeDay == _lastKnownToday;
    _lastKnownToday = now;
    if (wasViewingToday) _activeDay = now;
    _refresh();
  }

  /// Re-reads everything, for example after a restore.
  void reload() => _changed();

  // ─── Private ──────────────────────────────────────────────────────────────

  void _changed() {
    _history = null;
    _recents = null;
    _refresh();
  }

  void _refresh() {
    final entries = history[_activeDay] ?? const <MealEntry>[];
    _day = DayAggregation.from(entries.reversed.toList());
    notifyListeners();
  }
}
