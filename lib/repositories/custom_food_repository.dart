// lib/repositories/custom_food_repository.dart
//
// Foods the user created. Stored as snapshots because that is all a custom
// food is: a food whose only copy is on this device.

import '../database/hive_setup.dart';
import '../food/catalog_food.dart';
import '../models/food_reference_snapshot.dart';

class CustomFoodRepository {
  /// Every custom food, by name.
  List<CatalogFood> getAll() {
    return <CatalogFood>[
      for (final stored in HiveSetup.customFoodsBox.values) stored.toFood(),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  CatalogFood? getById(String id) => HiveSetup.customFoodsBox.get(id)?.toFood();

  Future<void> save(CatalogFood food) async {
    await HiveSetup.customFoodsBox.put(
      food.id,
      FoodReferenceSnapshot.fromFood(food),
    );
  }

  /// Removes the food. Meals logged from it keep their own numbers.
  Future<void> delete(String id) async {
    await HiveSetup.customFoodsBox.delete(id);
  }
}
