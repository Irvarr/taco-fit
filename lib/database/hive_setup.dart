// lib/database/hive_setup.dart
//
// Single entry point for all Hive initialization.
// Call HiveSetup.init() once during startup before the provider tree mounts.
//
// Box name constants are defined here so nothing else in the app
// holds magic strings. If you rename a box, you change it in one place.
//
// CORRUPTION POLICY
// Nothing in this file ever deletes, clears or recreates a box to recover from
// a failure. Turning recoverable corruption into guaranteed data loss is worse
// than failing to start. Errors propagate to AppBootstrap, which surfaces them
// to the user with the data left untouched. See docs/persistence_policy.md.

import 'package:hive_flutter/hive_flutter.dart';

import '../models/food_reference_snapshot.dart';
import '../models/meal_entry.dart';
import '../models/user_goals.dart';
import 'hive_type_ids.dart';

class HiveSetup {
  // ─── Box name constants ───────────────────────────────────────────────────
  static const String _mealsBoxName = 'meals';
  static const String _goalsBoxName = 'goals';
  static const String _appMetaBoxName = 'app_meta';
  static const String _foodSnapshotsBoxName = 'food_snapshots';

  // ─── Init ─────────────────────────────────────────────────────────────────

  /// Full initialization for the running app. Idempotent — safe to call again,
  /// which matters because the startup retry path re-runs it.
  ///
  /// Tests bypass this (it needs the path_provider platform channel) and call
  /// Hive.init() with a temp directory followed by [registerAdapters] and
  /// [openBoxes] directly.
  static Future<void> init() async {
    // Initializes Hive with the Flutter path_provider path automatically.
    await Hive.initFlutter();
    registerAdapters();
    await openBoxes();
  }

  /// Registers every type adapter, guarding against double registration in
  /// hot-restart and startup-retry scenarios.
  ///
  /// Type IDs come from [HiveTypeIds] so collisions are caught in one place.
  static void registerAdapters() {
    if (!Hive.isAdapterRegistered(HiveTypeIds.mealEntry)) {
      Hive.registerAdapter(MealEntryAdapter());
    }
    if (!Hive.isAdapterRegistered(HiveTypeIds.userGoals)) {
      Hive.registerAdapter(UserGoalsAdapter());
    }
    if (!Hive.isAdapterRegistered(HiveTypeIds.foodReferenceSnapshot)) {
      Hive.registerAdapter(FoodReferenceSnapshotAdapter());
    }
    if (!Hive.isAdapterRegistered(HiveTypeIds.servingSnapshot)) {
      Hive.registerAdapter(ServingSnapshotAdapter());
    }
  }

  /// Opens every box the app needs. Boxes must be open before any read/write.
  ///
  /// A failure here propagates untouched: no box is deleted or reset.
  static Future<void> openBoxes() async {
    await Hive.openBox<MealEntry>(_mealsBoxName);
    await Hive.openBox<UserGoals>(_goalsBoxName);
    await Hive.openBox<dynamic>(_appMetaBoxName);
    await Hive.openBox<FoodReferenceSnapshot>(_foodSnapshotsBoxName);
  }

  // ─── Box accessors ────────────────────────────────────────────────────────
  // Typed getters so repositories never hold raw string references.

  /// All logged meal entries, keyed by MealEntry.id.
  static Box<MealEntry> get mealsBox => Hive.box<MealEntry>(_mealsBoxName);

  /// Single-row goals store. Key is always 'goals'.
  static Box<UserGoals> get goalsBox => Hive.box<UserGoals>(_goalsBoxName);

  /// Small key/value store for app-level metadata that is not user content:
  /// the schema version and the local profile ID. Holds primitives only, so it
  /// needs no adapter and cannot break on a model change.
  static Box<dynamic> get appMetaBox => Hive.box<dynamic>(_appMetaBoxName);

  /// User-owned copies of referenced catalogue foods, keyed by food id.
  ///
  /// This is user data, not catalogue data: it exists precisely so a reference
  /// survives the catalogue being replaced, so it lives in Hive and is never
  /// cleared when the catalogue is.
  static Box<FoodReferenceSnapshot> get foodSnapshotsBox =>
      Hive.box<FoodReferenceSnapshot>(_foodSnapshotsBoxName);

  // ─── Teardown (tests / dev only) ─────────────────────────────────────────
  static Future<void> closeAll() async {
    await Hive.close();
  }
}
