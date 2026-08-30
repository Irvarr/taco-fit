// lib/food/food_resolver.dart
//
// Turns a stored food id back into something renderable, whatever has happened
// to the catalogue since the reference was made.
//
// Order:
//   1. the live catalogue, following supersession to the current record
//   2. the user's own snapshot
//   3. an explicit unavailable result carrying the id
//
// Never a bare null. A Saved Meal that references a withdrawn food shows the
// food, not a gap.
//
// Kept separate from FoodRepository on purpose: the repository answers "what
// does this source have", the resolver answers "what should the user see". A
// caller that wants strictly-live data can still use the repository directly,
// and cannot mistake a snapshot for catalogue data.

import '../repositories/food_snapshot_repository.dart';
import 'catalog_food.dart';
import 'food_repository.dart';
import 'food_resolution.dart';

class FoodResolver {
  final FoodRepository _catalog;
  final FoodSnapshotRepository _snapshots;

  const FoodResolver({
    required FoodRepository catalog,
    required FoodSnapshotRepository snapshots,
  })  : _catalog = catalog,
        _snapshots = snapshots;

  /// Resolves [foodId] through catalogue, then snapshot, then unavailable.
  Future<FoodResolution> resolve(String foodId) async {
    if (foodId.isEmpty) return const FoodUnavailable('');

    if (_catalog.isAvailable) {
      final direct = await _catalog.getById(foodId);
      if (direct != null) {
        if (direct.supersededBy == null) return FoodResolved(direct);

        // The id names an older record for a product that has a newer one.
        final current = await _catalog.currentVersionOf(foodId);
        if (current != null && current.id != foodId) {
          return FoodSuperseded(food: current, requestedId: foodId);
        }
        // The chain is broken (the replacement is missing). The old record is
        // still real data, so serve it rather than pretending it is gone.
        return FoodResolved(direct);
      }
    }

    final snapshot = _snapshots.get(foodId);
    if (snapshot != null) {
      return FoodFromSnapshot(
        food: snapshot.toFood(),
        capturedAt: snapshot.capturedAt,
      );
    }

    return FoodUnavailable(foodId);
  }

  /// Resolves several ids, preserving order.
  Future<List<FoodResolution>> resolveAll(Iterable<String> foodIds) async {
    return <FoodResolution>[
      for (final id in foodIds) await resolve(id),
    ];
  }

  /// Records a durable copy of [food] so a future reference to it survives the
  /// catalogue being replaced.
  ///
  /// Call when a reference is created — adding a Favourite, saving a meal.
  /// Existing snapshots are left alone: a copy the user saved months ago is
  /// already a valid fallback, and preserving it keeps their saved meal stable.
  Future<void> rememberReference(CatalogFood food) async {
    await _snapshots.captureIfAbsent(food);
  }

  /// Replaces the stored snapshot for [food] with its current catalogue state.
  ///
  /// For an explicit refresh. Never called implicitly during resolution, so
  /// reading a Saved Meal cannot quietly rewrite what the user saved.
  Future<void> refreshSnapshot(CatalogFood food) async {
    await _snapshots.capture(food);
  }
}
