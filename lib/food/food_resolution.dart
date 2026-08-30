// lib/food/food_resolution.dart
//
// THE RESOLUTION CONTRACT
// =======================
//
// Asking for a food never returns a bare null that a caller can forget to
// handle. It returns one of four explicit outcomes:
//
//   FoodResolved      the live catalogue has it
//   FoodSuperseded    the id is old; a newer record for the same product won
//   FoodFromSnapshot  the catalogue does not have it; the user's saved copy does
//   FoodUnavailable   neither has it
//
// The type is sealed, so a switch that forgets a case is a compile error
// rather than a Saved Meal item that silently vanishes from the UI.

import 'catalog_food.dart';

/// The outcome of resolving a food id.
sealed class FoodResolution {
  /// The id that was resolved. Always present, even when nothing was found —
  /// it is what lets the UI say which food is missing.
  final String foodId;

  const FoodResolution(this.foodId);

  /// The food, or null when unavailable.
  CatalogFood? get foodOrNull;

  /// Whether a usable food came back, from any layer.
  bool get isAvailable => foodOrNull != null;

  /// Whether the data came from the user's snapshot rather than the catalogue.
  bool get isFromSnapshot => this is FoodFromSnapshot;
}

/// Found in the live catalogue and current.
class FoodResolved extends FoodResolution {
  final CatalogFood food;

  FoodResolved(this.food) : super(food.id);

  @override
  CatalogFood? get foodOrNull => food;
}

/// The requested id was superseded; [food] is the current record.
///
/// Old references keep working and quietly follow the pointer, so a Favourite
/// saved against last year's label still opens the product it names.
class FoodSuperseded extends FoodResolution {
  /// The current record for the same commercial product.
  final CatalogFood food;

  /// The id originally asked for.
  final String requestedId;

  const FoodSuperseded({
    required this.food,
    required this.requestedId,
  }) : super(requestedId);

  @override
  CatalogFood? get foodOrNull => food;
}

/// Not in the catalogue, but the user has a saved copy.
///
/// The food renders and logs normally. The UI may mark it as coming from a
/// saved copy, which is honest rather than alarming.
class FoodFromSnapshot extends FoodResolution {
  final CatalogFood food;

  /// When the copy was taken.
  final DateTime capturedAt;

  FoodFromSnapshot({required this.food, required this.capturedAt})
      : super(food.id);

  @override
  CatalogFood? get foodOrNull => food;
}

/// Neither the catalogue nor a snapshot has it.
///
/// Still carries the id so the UI can name what is missing instead of
/// rendering an empty row.
class FoodUnavailable extends FoodResolution {
  const FoodUnavailable(super.foodId);

  @override
  CatalogFood? get foodOrNull => null;
}
