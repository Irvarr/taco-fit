// lib/models/meal_entry.dart
//
// MealEntry is a logged meal stored in Hive.
// It is a snapshot — macros are pre-calculated and stored at log time.
// This means past entries are never affected by future edits to foods.json.
//
// EDIT SEMANTICS: IMMUTABLE REPLACEMENT
// =====================================
// Every field is final and this class deliberately does NOT extend HiveObject,
// so the inherited `.save()` mutation path does not exist. To change an entry,
// build a new one with [copyWith] (which preserves [id]) and hand it to
// MealRepository.updateMeal, which replaces the stored value under the same
// key. Rationale and alternatives considered: docs/persistence_policy.md.
//
// TIME FIELDS: see lib/core/diary_date.dart for the full contract.
//   loggedAt      — event timestamp: the instant the entry was created.
//   updatedAt     — event timestamp: the instant it was last edited, or null.
//   diaryDateIso  — diary date: which calendar day the food counts towards.
//
// ⚠️  After editing this file, regenerate the adapter:
//     dart run build_runner build

import 'package:material_ui/material_ui.dart';
import 'package:hive_ce/hive_ce.dart';

import '../core/diary_date.dart';
import '../database/hive_type_ids.dart';

part 'meal_entry.g.dart';

// ─── MealCategory ─────────────────────────────────────────────────────────────

class MealCategory {
  static const String breakfast = 'breakfast';
  static const String lunch = 'lunch';
  static const String dinner = 'dinner';
  static const String snack = 'snack';

  static const List<String> all = [breakfast, lunch, dinner, snack];

  static String labelFor(String? category) {
    switch (category) {
      case breakfast:
        return 'Breakfast';
      case lunch:
        return 'Lunch';
      case dinner:
        return 'Dinner';
      case snack:
        return 'Snack';
      default:
        return 'Meal';
    }
  }

  static IconData iconFor(String? category) {
    switch (category) {
      case breakfast:
        return Icons.wb_sunny_outlined;
      case lunch:
        return Icons.wb_cloudy_outlined;
      case dinner:
        return Icons.nightlight_round;
      case snack:
        return Icons.cookie_outlined;
      default:
        return Icons.restaurant_outlined;
    }
  }

  /// Returns the most appropriate category for the current time of day.
  static String defaultForNow() {
    final hour = DateTime.now().hour;
    if (hour < 10) return breakfast;
    if (hour < 14) return lunch;
    if (hour < 18) return snack;
    return dinner;
  }
}

@HiveType(typeId: HiveTypeIds.mealEntry)
class MealEntry {
  /// Stable record ID. Generated once via Ids.newId() and never changed,
  /// including across edits, export and restore.
  @HiveField(0)
  final String id;

  /// References Food.id from foods.json — useful for re-log and future API lookup.
  @HiveField(1)
  final String foodId;

  /// Snapshot of the food name at log time (food names could change in future DB updates).
  @HiveField(2)
  final String foodName;

  /// Grams the user entered.
  @HiveField(3)
  final double grams;

  // Pre-calculated macros for the logged gram weight.
  @HiveField(4)
  final double calories;

  @HiveField(5)
  final double protein;

  @HiveField(6)
  final double carbs;

  @HiveField(7)
  final double fats;

  /// Snapshot of processingLevel at log time for color-coding in history.
  @HiveField(8)
  final String processingLevel;

  /// Event timestamp: the instant this entry was created.
  ///
  /// This is *not* what decides the diary day — see [diaryDate].
  @HiveField(9)
  final DateTime loggedAt;

  /// Meal category (breakfast / lunch / dinner / snack). Nullable for backward compat.
  @HiveField(10)
  final String? category;

  /// Diary date in canonical ISO 'YYYY-MM-DD' form.
  ///
  /// Nullable because entries written before this field existed do not carry
  /// it. Read through [diaryDate], never directly, so the legacy fallback and
  /// the malformed-value guard always apply.
  @HiveField(11)
  final String? diaryDateIso;

  /// Event timestamp of the last edit, or null if never edited.
  @HiveField(12)
  final DateTime? updatedAt;

  const MealEntry({
    required this.id,
    required this.foodId,
    required this.foodName,
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
    required this.processingLevel,
    required this.loggedAt,
    this.category,
    this.diaryDateIso,
    this.updatedAt,
  });

  /// The diary day this entry counts towards.
  ///
  /// Falls back to deriving the day from [loggedAt] when [diaryDateIso] is
  /// absent (an entry written before the field existed) or unparseable
  /// (corrupted value). The fallback reproduces exactly the behaviour the app
  /// had before diary dates were stored, so legacy rows keep the same day they
  /// have always displayed under.
  DiaryDate get diaryDate =>
      DiaryDate.tryParse(diaryDateIso) ?? DiaryDate.fromDateTime(loggedAt);

  /// Returns a copy with the given fields replaced, preserving [id].
  ///
  /// This is the only sanctioned way to modify a persisted entry. Passing null
  /// for an optional field leaves the existing value alone rather than
  /// clearing it; no caller needs to clear these fields, and keeping the rule
  /// simple avoids a sentinel-value API.
  MealEntry copyWith({
    String? foodId,
    String? foodName,
    double? grams,
    double? calories,
    double? protein,
    double? carbs,
    double? fats,
    String? processingLevel,
    DateTime? loggedAt,
    String? category,
    String? diaryDateIso,
    DateTime? updatedAt,
  }) {
    return MealEntry(
      id: id,
      foodId: foodId ?? this.foodId,
      foodName: foodName ?? this.foodName,
      grams: grams ?? this.grams,
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fats: fats ?? this.fats,
      processingLevel: processingLevel ?? this.processingLevel,
      loggedAt: loggedAt ?? this.loggedAt,
      category: category ?? this.category,
      diaryDateIso: diaryDateIso ?? this.diaryDateIso,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  String toString() =>
      'MealEntry($foodName, ${grams}g, ${calories.toStringAsFixed(0)} kcal, '
      '${diaryDate.iso})';
}
