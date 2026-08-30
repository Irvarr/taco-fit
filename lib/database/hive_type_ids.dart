// lib/database/hive_type_ids.dart
//
// THE HIVE TYPE ID REGISTRY
// =========================
//
// Every @HiveType in the app takes its typeId from this file. This is the
// single source of truth, so a collision is visible here rather than being
// discovered at runtime as corrupted or mis-decoded data.
//
// THE RULES
//
//   1. A type ID is permanent. Once a build carrying it has shipped, that ID
//      is burned forever. Never reuse it for a different model, even if the
//      original model is deleted — old devices still hold bytes tagged with it.
//   2. To retire a model, move its constant into [retired] and leave it there.
//      Do not delete the line.
//   3. New models take the next free ID and are added to [registered].
//   4. Never renumber an existing model.
//
// RESERVED RANGES
//
// Ranges are a planning aid, not an enforced constraint. They keep related
// models grouped so future phases have an obvious place to allocate from.
//
//   0-19    Core diary and goals  (meal entries, goals, profile)
//   20-39   Food catalogue        (custom foods, servings, favourites)
//   40-59   Saved meals, meal plans, grocery lists
//   60-79   Body metrics          (weight, body fat, activity)
//   80-99   Gamification          (XP, streaks, achievements, scores)
//   100+    Unallocated
//
// Only IDs actually in use are declared. Adapters and models are not created
// ahead of time merely to reserve space — the point is collision prevention,
// not speculative code.

/// Central allocation of Hive `typeId` values.
class HiveTypeIds {
  const HiveTypeIds._();

  // ─── 0-19: core diary and goals ────────────────────────────────────────────

  /// [MealEntry] — a single logged food entry.
  static const int mealEntry = 0;

  /// [UserGoals] — the single calorie and macro target row.
  static const int userGoals = 1;

  /// [FoodReferenceSnapshot] — a user-owned copy of a referenced catalogue
  /// food, so the reference survives the catalogue being replaced.
  static const int foodReferenceSnapshot = 2;

  /// [ServingSnapshot] — one serving inside a [FoodReferenceSnapshot].
  ///
  /// Its own type rather than JSON-in-a-string so servings stay typed and
  /// readable in storage.
  static const int servingSnapshot = 3;

  // ─── Registry ──────────────────────────────────────────────────────────────

  /// Every type ID currently backed by a live model and adapter.
  ///
  /// Asserted to be collision-free by test/database/hive_type_ids_test.dart.
  static const List<int> registered = <int>[
    mealEntry,
    userGoals,
    foodReferenceSnapshot,
    servingSnapshot,
  ];

  /// Type IDs that belonged to models which have since been removed.
  ///
  /// These stay permanently claimed and must never be handed out again.
  static const List<int> retired = <int>[];

  /// The next free ID. Bump this when allocating one.
  static const int nextAvailable = 4;
}
