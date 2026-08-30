// lib/repositories/food_snapshot_repository.dart
//
// The only place that talks to HiveSetup.foodSnapshotsBox.
//
// Snapshots are keyed by food id, so one referenced food has exactly one
// snapshot no matter how many Saved Meals, Favourites or plans point at it.

import '../database/hive_setup.dart';
import '../food/catalog_food.dart';
import '../models/food_reference_snapshot.dart';

class FoodSnapshotRepository {
  // ─── Read ───────────────────────────────────────────────────────────────

  /// The snapshot for [foodId], or null if the food has never been referenced.
  FoodReferenceSnapshot? get(String foodId) =>
      HiveSetup.foodSnapshotsBox.get(foodId);

  /// Whether a snapshot exists for [foodId].
  bool has(String foodId) => HiveSetup.foodSnapshotsBox.containsKey(foodId);

  /// Every stored snapshot. Used by export and by future maintenance.
  List<FoodReferenceSnapshot> getAll() =>
      HiveSetup.foodSnapshotsBox.values.toList(growable: false);

  int get count => HiveSetup.foodSnapshotsBox.length;

  // ─── Write ──────────────────────────────────────────────────────────────

  /// Stores or replaces the snapshot for a food.
  ///
  /// Call when a food is first referenced, and again to refresh a stale copy.
  Future<void> capture(CatalogFood food, {DateTime? at}) async {
    await HiveSetup.foodSnapshotsBox.put(
      food.id,
      FoodReferenceSnapshot.fromFood(food, at: at),
    );
  }

  /// Stores a snapshot directly, for restore and tests.
  Future<void> put(FoodReferenceSnapshot snapshot) async {
    await HiveSetup.foodSnapshotsBox.put(snapshot.foodId, snapshot);
  }

  /// Captures [food] only if nothing is stored for it yet.
  ///
  /// The normal path when a reference is created: an existing snapshot is
  /// already a valid fallback, and leaving it alone keeps a food a user saved
  /// months ago exactly as it was.
  Future<FoodReferenceSnapshot> captureIfAbsent(
    CatalogFood food, {
    DateTime? at,
  }) async {
    final existing = get(food.id);
    if (existing != null) return existing;
    final snapshot = FoodReferenceSnapshot.fromFood(food, at: at);
    await HiveSetup.foodSnapshotsBox.put(snapshot.foodId, snapshot);
    return snapshot;
  }

  /// Removes the snapshot for [foodId].
  ///
  /// Only safe once nothing references the food. There is no reference
  /// counting yet — Saved Meals do not exist — so this stays unused by
  /// production code until they do.
  Future<void> remove(String foodId) async {
    await HiveSetup.foodSnapshotsBox.delete(foodId);
  }
}
