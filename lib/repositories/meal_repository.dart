// lib/repositories/meal_repository.dart
//
// MealRepository is the ONLY place that talks to HiveSetup.mealsBox.
// Providers call this — they never import HiveSetup directly.
//
// This is the seam that makes cloud sync possible later.
// To add a remote backend: create a repository that implements the same
// public interface, and swap it in via dependency injection at startup.
// Zero provider or screen changes required.
//
// Date handling: every day-scoped query keys off MealEntry.diaryDate, the
// stored calendar day, never off a timezone-derived timestamp. See
// lib/core/diary_date.dart.

import '../core/diary_date.dart';
import '../database/hive_setup.dart';
import '../models/meal_entry.dart';

class MealRepository {
  // ─── Write ──────────────────────────────────────────────────────────────

  /// Persist a new meal entry. Key is the entry's stable record ID.
  Future<void> addMeal(MealEntry entry) async {
    await HiveSetup.mealsBox.put(entry.id, entry);
  }

  /// Stores several entries as one write.
  Future<void> addMeals(Iterable<MealEntry> entries) async {
    await HiveSetup.mealsBox.putAll(<String, MealEntry>{
      for (final entry in entries) entry.id: entry,
    });
  }

  /// Replace an existing meal entry with an edited copy.
  ///
  /// Immutable replacement: [updated] must be a copyWith-derived entry that
  /// keeps the original [MealEntry.id], because that ID is the storage key.
  /// Throws StateError if no entry with that ID exists, since silently
  /// inserting a "new" record under an edit call would hide a real bug.
  Future<void> updateMeal(MealEntry updated) async {
    final box = HiveSetup.mealsBox;
    if (!box.containsKey(updated.id)) {
      throw StateError(
        'Cannot update meal ${updated.id}: no entry with that ID exists.',
      );
    }
    await box.put(updated.id, updated);
  }

  /// Delete a single meal entry by its record ID.
  Future<void> deleteMeal(String id) async {
    await HiveSetup.mealsBox.delete(id);
  }

  // ─── Read ───────────────────────────────────────────────────────────────

  /// A single entry by record ID, or null if it does not exist.
  MealEntry? getMealById(String id) => HiveSetup.mealsBox.get(id);

  /// All meals for a diary date, sorted oldest → newest by log time.
  List<MealEntry> getMealsForDate(DiaryDate date) {
    return HiveSetup.mealsBox.values
        .where((entry) => entry.diaryDate == date)
        .toList()
      ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
  }

  /// All meals across all time, sorted newest → oldest.
  /// Used by the history screen.
  List<MealEntry> getAllMeals() {
    return HiveSetup.mealsBox.values.toList()
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
  }

  /// Meals grouped by diary date, newest date first.
  Map<DiaryDate, List<MealEntry>> getMealsGroupedByDate() {
    final grouped = <DiaryDate, List<MealEntry>>{};
    for (final entry in getAllMeals()) {
      grouped.putIfAbsent(entry.diaryDate, () => []).add(entry);
    }
    // Ordered by the day itself: food logged today for last week belongs to
    // last week, however recently it was typed in.
    final days = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    return <DiaryDate, List<MealEntry>>{for (final d in days) d: grouped[d]!};
  }
}
