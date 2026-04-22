// lib/repositories/meal_repository.dart
//
// MealRepository is the ONLY place that talks to HiveSetup.mealsBox.
// Providers call this — they never import HiveSetup directly.
//
// This is the seam that makes cloud sync possible later.
// To add Firebase: create a FirebaseMealRepository that implements the same
// public interface, and swap it in via dependency injection in main.dart.
// Zero provider or screen changes required.

import '../database/hive_setup.dart';
import '../models/meal_entry.dart';

class MealRepository {
  // ─── Write ──────────────────────────────────────────────────────────────

  /// Persist a new meal entry. Key is the entry's UUID.
  Future<void> addMeal(MealEntry entry) async {
    await HiveSetup.mealsBox.put(entry.id, entry);
  }

  /// Delete a single meal entry by its UUID.
  Future<void> deleteMeal(String id) async {
    await HiveSetup.mealsBox.delete(id);
  }

  // ─── Read ───────────────────────────────────────────────────────────────

  /// All meals for a specific calendar date, sorted oldest → newest.
  /// Date comparison is local-time only — no UTC conversion.
  List<MealEntry> getMealsForDate(DateTime date) {
    final target = _stripTime(date);
    return HiveSetup.mealsBox.values
        .where((entry) => _stripTime(entry.loggedAt) == target)
        .toList()
      ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
  }

  /// All meals across all time, sorted newest → oldest.
  /// Used by the history screen.
  List<MealEntry> getAllMeals() {
    return HiveSetup.mealsBox.values.toList()
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
  }

  /// Meals grouped by calendar date (date-only key, no time component).
  /// Returns a LinkedHashMap sorted newest date first.
  Map<DateTime, List<MealEntry>> getMealsGroupedByDate() {
    final all = getAllMeals(); // already newest-first
    final Map<DateTime, List<MealEntry>> grouped = {};

    for (final entry in all) {
      final key = _stripTime(entry.loggedAt);
      grouped.putIfAbsent(key, () => []).add(entry);
    }
    return grouped;
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────

  /// Returns a DateTime with only year/month/day — used as a map key.
  static DateTime _stripTime(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day);
}
