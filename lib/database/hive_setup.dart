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
// to the user with the data left untouched. A damaged file is copied before it
// is repaired; see box_recovery.dart and docs/persistence_policy.md §7.

import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../models/food_reference_snapshot.dart';
import '../models/meal_entry.dart';
import '../models/user_goals.dart';
import 'box_recovery.dart';
import 'hive_type_ids.dart';

class HiveSetup {
  // ─── Box name constants ───────────────────────────────────────────────────
  static const String _mealsBoxName = 'meals';
  static const String _goalsBoxName = 'goals';
  static const String _appMetaBoxName = 'app_meta';
  static const String _foodSnapshotsBoxName = 'food_snapshots';
  static const String _customFoodsBoxName = 'custom_foods';

  // ─── Init ─────────────────────────────────────────────────────────────────

  /// Repairs made while opening boxes in this process, oldest first.
  ///
  /// Empty on a healthy start. Surfaced to the user by AppShell, because a
  /// repair can mean an entry is missing and they should not have to notice
  /// that on their own.
  static List<BoxRecovery> get recoveries => List.unmodifiable(_recoveries);
  static final List<BoxRecovery> _recoveries = <BoxRecovery>[];

  /// Full initialization for the running app. Idempotent — safe to call again,
  /// which matters because the startup retry path re-runs it.
  static Future<void> init() async {
    // The same directory Hive.initFlutter() resolves by default. Asking for it
    // here as well is what lets recovery find the files.
    await Hive.initFlutter();
    final directory = await getApplicationDocumentsDirectory();
    registerAdapters();
    await _openBoxes(directory.path);
  }

  /// [init] for a known directory, without the path_provider platform channel.
  /// Tests use it to run the production open path against a temp directory.
  static Future<void> initAt(String directory) async {
    Hive.init(directory);
    registerAdapters();
    await _openBoxes(directory);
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
  /// No box is ever deleted, reset or silently truncated. A damaged file is
  /// preserved and repaired; any other failure propagates untouched.
  static Future<void> _openBoxes(String directory) async {
    Future<void> open<T>(String name) async {
      await BoxRecoverer.open<T>(
        name,
        directory: directory,
        onRecovered: _recoveries.add,
      );
    }

    await open<MealEntry>(_mealsBoxName);
    await open<UserGoals>(_goalsBoxName);
    await open<dynamic>(_appMetaBoxName);
    await open<FoodReferenceSnapshot>(_foodSnapshotsBoxName);
    await open<FoodReferenceSnapshot>(_customFoodsBoxName);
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

  /// Foods the user created, keyed by `custom:<uuid>`.
  ///
  /// The same record type as [foodSnapshotsBox], in its own box because these
  /// are the only copy: a snapshot can be captured again, a custom food cannot.
  static Box<FoodReferenceSnapshot> get customFoodsBox =>
      Hive.box<FoodReferenceSnapshot>(_customFoodsBoxName);

  // ─── Teardown (tests / dev only) ─────────────────────────────────────────
  static Future<void> closeAll() async {
    await Hive.close();
    _recoveries.clear();
  }
}
