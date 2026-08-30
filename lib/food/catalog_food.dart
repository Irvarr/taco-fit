// lib/food/catalog_food.dart
//
// The canonical production food type — the `Food` entity of the Phase 3
// contract (docs/food_architecture_review.md §24).
//
// Named CatalogFood rather than Food only to avoid colliding with the legacy
// lib/models/food.dart, which still backs the 40-item assets/foods.json until
// Phase 5 retires it. Two live classes called `Food` would be a standing
// import hazard for no benefit.
//
// Despite the name it is not USDA-only: `source` also covers custom foods and
// future cached remote foods, all of which use this same shape.
//
// This is a domain type. It carries no SQLite row ids, no FDC sampling
// metadata, no lab methods, no publication dates — none of which change what
// the app shows or computes.
//
// NUTRITION IS PER 100 BASE UNITS, matching how FDC publishes generic foods
// and how the catalogue stores everything.

import 'food_id.dart';
import 'food_source.dart';
import 'gtin.dart';
import 'nutrient_amounts.dart';
import 'nutrient_registry.dart';
import 'serving.dart';

/// A food from the catalogue, a custom food, or a cached remote food.
class CatalogFood {
  /// Stable namespaced id, e.g. `usda:sr_legacy:171077`. See [FoodId].
  final String id;

  /// Which dataset or origin. See [FoodSource].
  final String source;

  /// Upstream reference — the FDC id for USDA foods.
  final String sourceRef;

  /// Display name.
  final String name;

  /// Brand or manufacturer. Null for generic foods.
  final String? brand;

  /// FDC or user category, used for grouping and branded curation.
  final String? category;

  /// Normalised GTIN-14, or null. **Not** an identity — see [FoodId].
  final String? barcode;

  /// Unit the per-100 nutrition is measured in: 'g' or 'ml'.
  final String baseUnit;

  // ── Core nutrients, per 100 base units ─────────────────────────────────
  // Columns on the food table so search results and the diary read them
  // without a join. Nullable because a source may not report even these.

  final double? kcalPer100;
  final double? proteinPer100;
  final double? carbPer100;
  final double? fatPer100;

  /// Every other nutrient, per 100 base units, in registry canonical units.
  /// Absence means unknown, never zero.
  final NutrientAmounts extendedNutrients;

  /// Ways to measure this food out. May be empty; grams always work anyway.
  final List<Serving> servings;

  /// How processed the food is, or null when unknown.
  ///
  /// Nullable by decision: USDA publishes no NOVA or equivalent
  /// classification, so catalogue foods import as null rather than being
  /// assigned a guess. Existing logged values stay valid and custom foods may
  /// set it. This is a compatibility field, not a classification system —
  /// nothing here infers a level. See docs/food_architecture_review.md §22.
  final String? processingLevel;

  /// Id of the record that replaced this one, or null if current.
  ///
  /// Set when several catalogue records describe the same commercial product
  /// (same GTIN) and one was chosen as current at import time. A superseded
  /// record stays resolvable so old references keep working, but is excluded
  /// from search.
  final String? supersededBy;

  /// Whether the food is hidden from search while remaining resolvable.
  ///
  /// Archival is a visibility state, never a deletion — a Saved Meal pointing
  /// at an archived food must keep working.
  final bool archived;

  /// Which catalogue build produced this record. Null for custom foods.
  final String? catalogVersion;

  /// Search ranking prior derived from [source].
  final int dataQuality;

  CatalogFood({
    required this.id,
    required this.source,
    required this.sourceRef,
    required this.name,
    this.brand,
    this.category,
    String? barcode,
    this.baseUnit = 'g',
    this.kcalPer100,
    this.proteinPer100,
    this.carbPer100,
    this.fatPer100,
    NutrientAmounts? extendedNutrients,
    List<Serving>? servings,
    this.processingLevel,
    this.supersededBy,
    this.archived = false,
    this.catalogVersion,
    int? dataQuality,
  })  : barcode = Gtin.normalize(barcode),
        extendedNutrients = extendedNutrients ?? NutrientAmounts.empty,
        servings = List<Serving>.unmodifiable(servings ?? const <Serving>[]),
        dataQuality = dataQuality ?? FoodSource.rankingPriorFor(source);

  /// Builds a food, deriving its stable id from source and reference.
  ///
  /// The preferred constructor for importers: it makes producing an
  /// inconsistent id impossible.
  factory CatalogFood.fromSource({
    required String source,
    required String sourceRef,
    required String name,
    String? brand,
    String? category,
    String? barcode,
    String baseUnit = 'g',
    double? kcalPer100,
    double? proteinPer100,
    double? carbPer100,
    double? fatPer100,
    NutrientAmounts? extendedNutrients,
    List<Serving>? servings,
    String? processingLevel,
    String? supersededBy,
    bool archived = false,
    String? catalogVersion,
  }) {
    return CatalogFood(
      id: FoodId.forSource(source, sourceRef),
      source: source,
      sourceRef: sourceRef,
      name: name,
      brand: brand,
      category: category,
      barcode: barcode,
      baseUnit: baseUnit,
      kcalPer100: kcalPer100,
      proteinPer100: proteinPer100,
      carbPer100: carbPer100,
      fatPer100: fatPer100,
      extendedNutrients: extendedNutrients,
      servings: servings,
      processingLevel: processingLevel,
      supersededBy: supersededBy,
      archived: archived,
      catalogVersion: catalogVersion,
    );
  }

  /// Whether this record was replaced by a newer one for the same product.
  bool get isSuperseded => supersededBy != null;

  /// Whether the food should appear in search results.
  bool get isSearchable => !archived && !isSuperseded;

  /// The preferred serving, or null when the food only supports grams.
  Serving? get defaultServing {
    for (final serving in servings) {
      if (serving.isDefault) return serving;
    }
    return servings.isNotEmpty ? servings.first : null;
  }

  /// Servings that can be converted to a mass.
  List<Serving> get convertibleServings =>
      servings.where((s) => s.isConvertible).toList(growable: false);

  /// The amount of [nutrientId] per 100 base units, or null when unknown.
  ///
  /// Reads core nutrients from their columns and everything else from the
  /// extended set, so callers need not know which is which.
  double? nutrientPer100(String nutrientId) {
    switch (nutrientId) {
      case NutrientId.energyKcal:
        return kcalPer100;
      case NutrientId.protein:
        return proteinPer100;
      case NutrientId.carbohydrate:
        return carbPer100;
      case NutrientId.fat:
        return fatPer100;
      default:
        return extendedNutrients[nutrientId];
    }
  }

  /// Every known nutrient for this food, core and extended together.
  ///
  /// Nutrients the source did not report stay absent.
  NutrientAmounts get allNutrients {
    final combined = <String, double>{...extendedNutrients.asMap()};
    void put(String id, double? value) {
      if (value != null) combined[id] = value;
    }

    put(NutrientId.energyKcal, kcalPer100);
    put(NutrientId.protein, proteinPer100);
    put(NutrientId.carbohydrate, carbPer100);
    put(NutrientId.fat, fatPer100);
    return NutrientAmounts.from(combined);
  }

  /// Nutrients for [grams] of this food, scaled from the per-100 values.
  ///
  /// Unknown nutrients stay unknown — scaling never fills a gap.
  NutrientAmounts nutrientsForGrams(double grams) {
    if (!grams.isFinite || grams <= 0) return NutrientAmounts.empty;
    return allNutrients.scaled(grams / 100.0);
  }

  /// Nutrients for [quantity] of [serving], or null when that serving has no
  /// known gram equivalent.
  ///
  /// Null is the honest answer for "1 container" of unknown weight; the caller
  /// decides whether to ask the user for a weight or show the serving alone.
  NutrientAmounts? nutrientsForServing(Serving serving, double quantity) {
    final grams = serving.gramsFor(quantity);
    if (grams == null) return null;
    return nutrientsForGrams(grams);
  }

  CatalogFood copyWith({
    String? name,
    String? brand,
    String? category,
    String? barcode,
    String? baseUnit,
    double? kcalPer100,
    double? proteinPer100,
    double? carbPer100,
    double? fatPer100,
    NutrientAmounts? extendedNutrients,
    List<Serving>? servings,
    String? processingLevel,
    String? supersededBy,
    bool? archived,
    String? catalogVersion,
  }) {
    return CatalogFood(
      id: id,
      source: source,
      sourceRef: sourceRef,
      name: name ?? this.name,
      brand: brand ?? this.brand,
      category: category ?? this.category,
      barcode: barcode ?? this.barcode,
      baseUnit: baseUnit ?? this.baseUnit,
      kcalPer100: kcalPer100 ?? this.kcalPer100,
      proteinPer100: proteinPer100 ?? this.proteinPer100,
      carbPer100: carbPer100 ?? this.carbPer100,
      fatPer100: fatPer100 ?? this.fatPer100,
      extendedNutrients: extendedNutrients ?? this.extendedNutrients,
      servings: servings ?? this.servings,
      processingLevel: processingLevel ?? this.processingLevel,
      supersededBy: supersededBy ?? this.supersededBy,
      archived: archived ?? this.archived,
      catalogVersion: catalogVersion ?? this.catalogVersion,
      dataQuality: dataQuality,
    );
  }

  @override
  String toString() =>
      'CatalogFood($id, $name${brand != null ? ' [$brand]' : ''})';
}
