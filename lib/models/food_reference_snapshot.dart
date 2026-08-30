// lib/models/food_reference_snapshot.dart
//
// A user-owned copy of a catalogue food.
//
// WHY THIS EXISTS
// The SQLite catalogue is disposable: it is replaced wholesale on every app
// update, and a food can disappear from a later USDA release. Anything the
// user has *referenced* — a Saved Meal ingredient, a Favourite, a planned meal
// — must survive that. So when a food is first referenced, enough of it is
// copied into Hive to stand alone.
//
// Resolution order is then: live catalogue -> this snapshot -> an explicit
// unavailable state. A Saved Meal item never silently disappears.
//
// SCOPE OF THE COPY
// This is deliberately not the whole catalogue record. It holds what is needed
// to render, scale and log the food without the catalogue: identity, name,
// brand, base unit, core and extended nutrients, and servings by value.
// Excluded: category, search text, ranking prior, barcode — all either
// re-derivable or irrelevant offline.
//
// ONE SNAPSHOT PER FOOD, keyed by food id, shared by every reference to it.
// A food used by five Saved Meals has one snapshot, not five.
//
// ⚠️  After editing this file, regenerate the adapters:
//     dart run build_runner build --delete-conflicting-outputs

import 'package:hive/hive.dart';

import '../database/hive_type_ids.dart';
import '../food/catalog_food.dart';
import '../food/nutrient_amounts.dart';
import '../food/nutrient_registry.dart';
import '../food/serving.dart';

part 'food_reference_snapshot.g.dart';

/// One serving, stored by value inside a [FoodReferenceSnapshot].
///
/// Carries no catalogue row id — those are not stable across catalogue
/// rebuilds. See lib/food/serving.dart.
@HiveType(typeId: HiveTypeIds.servingSnapshot)
class ServingSnapshot {
  @HiveField(0)
  final double amount;

  @HiveField(1)
  final String description;

  /// Null means no known gram equivalent. Never a guess.
  @HiveField(2)
  final double? grams;

  @HiveField(3)
  final bool isDefault;

  @HiveField(4)
  final String source;

  const ServingSnapshot({
    required this.amount,
    required this.description,
    this.grams,
    this.isDefault = false,
    this.source = ServingSource.fdcPortion,
  });

  factory ServingSnapshot.fromDomain(Serving serving) => ServingSnapshot(
        amount: serving.amount,
        description: serving.description,
        grams: serving.grams,
        isDefault: serving.isDefault,
        source: serving.source,
      );

  Serving toDomain() => Serving(
        amount: amount,
        description: description,
        grams: grams,
        isDefault: isDefault,
        source: source,
      );

  @override
  String toString() => 'ServingSnapshot($amount $description)';
}

/// A durable copy of a food the user has referenced.
@HiveType(typeId: HiveTypeIds.foodReferenceSnapshot)
class FoodReferenceSnapshot {
  /// The stable catalogue food id this snapshots. Also the storage key.
  @HiveField(0)
  final String foodId;

  /// Which dataset or origin it came from.
  @HiveField(1)
  final String source;

  @HiveField(2)
  final String name;

  @HiveField(3)
  final String? brand;

  /// Unit the per-100 nutrition is in: 'g' or 'ml'.
  @HiveField(4)
  final String baseUnit;

  // Core nutrients per 100 base units. Null means the source never reported
  // it — not zero.
  @HiveField(5)
  final double? kcalPer100;

  @HiveField(6)
  final double? proteinPer100;

  @HiveField(7)
  final double? carbPer100;

  @HiveField(8)
  final double? fatPer100;

  /// Extended nutrients per 100 base units, in registry canonical units.
  /// A missing key means unknown.
  @HiveField(9)
  final Map<String, double> extendedNutrients;

  /// Servings by value.
  @HiveField(10)
  final List<ServingSnapshot> servings;

  /// Nullable — USDA foods have none. See CatalogFood.processingLevel.
  @HiveField(11)
  final String? processingLevel;

  /// The catalogue build this was captured from, for diagnostics.
  @HiveField(12)
  final String? catalogVersion;

  /// When the copy was taken. An event timestamp, per the Phase 1 contract.
  @HiveField(13)
  final DateTime capturedAt;

  FoodReferenceSnapshot({
    required this.foodId,
    required this.source,
    required this.name,
    this.brand,
    this.baseUnit = 'g',
    this.kcalPer100,
    this.proteinPer100,
    this.carbPer100,
    this.fatPer100,
    Map<String, double>? extendedNutrients,
    List<ServingSnapshot>? servings,
    this.processingLevel,
    this.catalogVersion,
    required this.capturedAt,
  })  : extendedNutrients = extendedNutrients ?? const <String, double>{},
        servings = servings ?? const <ServingSnapshot>[];

  /// Captures [food] as it stands now.
  factory FoodReferenceSnapshot.fromFood(CatalogFood food, {DateTime? at}) {
    return FoodReferenceSnapshot(
      foodId: food.id,
      source: food.source,
      name: food.name,
      brand: food.brand,
      baseUnit: food.baseUnit,
      kcalPer100: food.kcalPer100,
      proteinPer100: food.proteinPer100,
      carbPer100: food.carbPer100,
      fatPer100: food.fatPer100,
      extendedNutrients: Map<String, double>.of(
        food.extendedNutrients.asMap(),
      ),
      servings: food.servings.map(ServingSnapshot.fromDomain).toList(),
      processingLevel: food.processingLevel,
      catalogVersion: food.catalogVersion,
      capturedAt: at ?? DateTime.now(),
    );
  }

  /// Rebuilds a usable food from the snapshot.
  ///
  /// [sourceRef] is recovered from the id, so a snapshot restored on a device
  /// whose catalogue never had this food still produces a complete object.
  CatalogFood toFood() {
    return CatalogFood(
      id: foodId,
      source: source,
      sourceRef: _sourceRefFromId(foodId),
      name: name,
      brand: brand,
      baseUnit: baseUnit,
      kcalPer100: kcalPer100,
      proteinPer100: proteinPer100,
      carbPer100: carbPer100,
      fatPer100: fatPer100,
      extendedNutrients: NutrientAmounts.from(extendedNutrients),
      servings: servings.map((s) => s.toDomain()).toList(),
      processingLevel: processingLevel,
      catalogVersion: catalogVersion,
    );
  }

  /// Nutrients per 100 base units, core and extended combined.
  NutrientAmounts get nutrients {
    final combined = <String, double>{...extendedNutrients};
    void put(String id, double? value) {
      if (value != null) combined[id] = value;
    }

    put(NutrientId.energyKcal, kcalPer100);
    put(NutrientId.protein, proteinPer100);
    put(NutrientId.carbohydrate, carbPer100);
    put(NutrientId.fat, fatPer100);
    return NutrientAmounts.from(combined);
  }

  static String _sourceRefFromId(String id) {
    final index = id.lastIndexOf(':');
    return index >= 0 && index < id.length - 1 ? id.substring(index + 1) : id;
  }

  @override
  String toString() => 'FoodReferenceSnapshot($foodId, $name)';
}
