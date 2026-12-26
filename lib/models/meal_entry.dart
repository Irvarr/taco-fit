// lib/models/meal_entry.dart
//
// MealEntry is a logged meal stored in Hive.
// It is a snapshot — nutrients are calculated and stored at log time, so past
// entries never change when the food catalogue does.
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

import 'package:hive_ce/hive_ce.dart';

import '../core/diary_date.dart';
import '../database/hive_type_ids.dart';
import '../food/catalog_food.dart';
import '../food/nutrient_amounts.dart';
import '../food/nutrient_registry.dart';
import '../food/portion.dart';
import '../food/serving.dart';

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

  /// Returns the most appropriate category for the current time of day.
  static String defaultForNow([DateTime? now]) {
    final hour = (now ?? DateTime.now()).hour;
    if (hour < 10) return breakfast;
    if (hour < 14) return lunch;
    if (hour < 18) return snack;
    return dinner;
  }
}

@HiveType(typeId: HiveTypeIds.mealEntry)
class MealEntry {
  /// [foodId] of an entry typed in as bare calories, with no food behind it.
  static const String quickAddFoodId = 'quick_add';

  /// [processingLevel] when nobody has classified the food. USDA does not.
  static const String processingUnknown = 'unknown';

  /// Stable record ID. Generated once via Ids.newId() and never changed,
  /// including across edits, export and restore.
  @HiveField(0)
  final String id;

  /// The food this came from (see FoodId), [quickAddFoodId], or a short name
  /// such as 'whole_egg' from the 40-food list the first versions shipped.
  @HiveField(1)
  final String foodId;

  /// Snapshot of the food name at log time (food names could change in future DB updates).
  @HiveField(2)
  final String foodName;

  /// Weight eaten. 0 for a quick add, which has no weight.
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

  /// Fibre, sodium and the rest, for the amount eaten, keyed by NutrientId.
  ///
  /// Null on entries logged before this existed. A nutrient missing from the
  /// map was not reported for the food, which is not the same as zero.
  @HiveField(13)
  final Map<String, double>? nutrients;

  /// How the amount was entered, for display: 2 of "large", 1.5 of "cup".
  /// Null when it was entered in grams before units existed.
  @HiveField(14)
  final double? servingQuantity;

  @HiveField(15)
  final String? servingUnit;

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
    this.nutrients,
    this.servingQuantity,
    this.servingUnit,
  });

  /// Snapshots [portion] of [food].
  factory MealEntry.fromFood({
    required String id,
    required CatalogFood food,
    required Portion portion,
    required String category,
    required DiaryDate diaryDate,
    required DateTime loggedAt,
    DateTime? updatedAt,
  }) {
    final factor = portion.grams / 100;
    return MealEntry(
      id: id,
      foodId: food.id,
      foodName: food.name,
      grams: portion.grams,
      calories: (food.kcalPer100 ?? 0) * factor,
      protein: (food.proteinPer100 ?? 0) * factor,
      carbs: (food.carbPer100 ?? 0) * factor,
      fats: (food.fatPer100 ?? 0) * factor,
      processingLevel: food.processingLevel ?? processingUnknown,
      loggedAt: loggedAt,
      updatedAt: updatedAt,
      category: category,
      diaryDateIso: diaryDate.iso,
      nutrients: Map<String, double>.of(
        food.extendedNutrients.scaled(factor).asMap(),
      ),
      servingQuantity: portion.quantity,
      servingUnit: portion.unit.label,
    );
  }

  bool get isQuickAdd => foodId == quickAddFoodId;

  /// "2 large", "150 g", or empty for a quick add.
  String get amountLabel => Portion.describe(
    grams: grams,
    quantity: servingQuantity,
    unit: servingUnit,
  );

  /// Everything known about what was eaten, core and extended together.
  NutrientAmounts get allNutrients => NutrientAmounts.from(<String, double>{
    ...?nutrients,
    NutrientId.energyKcal: calories,
    NutrientId.protein: protein,
    NutrientId.carbohydrate: carbs,
    NutrientId.fat: fats,
  });

  /// The food as this entry recorded it, for when the original cannot be
  /// found: a deleted custom food, or one of the early built-in foods.
  ///
  /// Null for a quick add, which has no weight to scale from.
  CatalogFood? toFood() {
    if (grams <= 0) return null;
    final factor = 100 / grams;
    final quantity = servingQuantity;
    final unit = servingUnit;
    return CatalogFood(
      id: foodId,
      source: '',
      sourceRef: '',
      name: foodName,
      kcalPer100: calories * factor,
      proteinPer100: protein * factor,
      carbPer100: carbs * factor,
      fatPer100: fats * factor,
      extendedNutrients: NutrientAmounts.from(
        nutrients ?? const <String, double>{},
      ).scaled(factor),
      processingLevel: processingLevel == processingUnknown
          ? null
          : processingLevel,
      servings: <Serving>[
        if (quantity != null && unit != null && quantity > 0 && unit != 'g')
          Serving(
            amount: 1,
            description: unit,
            grams: grams / quantity,
            isDefault: true,
          ),
      ],
    );
  }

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
    Map<String, double>? nutrients,
    double? servingQuantity,
    String? servingUnit,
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
      nutrients: nutrients ?? this.nutrients,
      servingQuantity: servingQuantity ?? this.servingQuantity,
      servingUnit: servingUnit ?? this.servingUnit,
    );
  }

  @override
  String toString() =>
      'MealEntry($foodName, ${grams}g, ${calories.toStringAsFixed(0)} kcal, '
      '${diaryDate.iso})';
}
