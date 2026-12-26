// lib/food/nutrient_registry.dart
//
// THE CANONICAL NUTRIENT REGISTRY
// ===============================
//
// Every nutrient amount in Taco Tuesday is stored against one of these
// definitions, in that definition's canonical unit. There is deliberately no
// bare `Map<String, double>` anywhere in the food domain: a number without a
// unit is a bug waiting to be displayed.
//
// CORE vs EXTENDED
// Calories, protein, carbohydrate and fat are "core": they appear on nearly
// every food row the user sees, so they are columns on the food table and are
// read without a join. Everything else — fiber included — lives in the
// extended nutrient table. Fiber was moved out of core during the Phase 3
// review: it is frequently absent from branded label data and is not shown per
// search result. See docs/food_architecture_review.md §12.
//
// UNIT CONVERSION IS PER-NUTRIENT AND MOSTLY FORBIDDEN
// There is no generic "convert IU" helper here, on purpose. See
// [NutrientConversion].

/// Canonical units. Stored as a string, never an ordinal.
class NutrientUnit {
  const NutrientUnit._();

  static const String kcal = 'kcal';
  static const String grams = 'g';
  static const String milligrams = 'mg';
  static const String micrograms = 'ug';

  static const List<String> all = <String>[kcal, grams, milligrams, micrograms];

  /// How the unit is written in the UI. 'ug' displays as 'µg'.
  static String symbolFor(String unit) => unit == micrograms ? 'µg' : unit;
}

/// Grouping used for display ordering and progressive disclosure.
class NutrientCategory {
  const NutrientCategory._();

  static const String energy = 'energy';
  static const String macro = 'macro';
  static const String carbComponent = 'carb_component';
  static const String lipid = 'lipid';
  static const String mineral = 'mineral';
  static const String vitamin = 'vitamin';
}

/// Stable nutrient identifiers. These strings are persisted and permanent.
class NutrientId {
  const NutrientId._();

  static const String energyKcal = 'energy_kcal';
  static const String protein = 'protein';
  static const String carbohydrate = 'carbohydrate';
  static const String fat = 'fat';
  static const String fiber = 'fiber';
  static const String sugar = 'sugar';
  static const String saturatedFat = 'saturated_fat';
  static const String monounsaturatedFat = 'monounsaturated_fat';
  static const String polyunsaturatedFat = 'polyunsaturated_fat';
  static const String transFat = 'trans_fat';
  static const String cholesterol = 'cholesterol';
  static const String sodium = 'sodium';
  static const String potassium = 'potassium';
  static const String calcium = 'calcium';
  static const String iron = 'iron';
  static const String vitaminD = 'vitamin_d';
  static const String vitaminARae = 'vitamin_a_rae';
  static const String vitaminC = 'vitamin_c';
}

/// One nutrient's identity, unit and presentation metadata.
class NutrientDefinition {
  /// Stable persisted id.
  final String id;

  /// Human-readable label.
  final String displayName;

  /// Canonical unit. Every stored amount for this nutrient is in this unit.
  final String unit;

  /// Grouping for display.
  final String category;

  /// Sort position in nutrient lists.
  final int displayOrder;

  /// Whether it shows without expanding a "more nutrients" section.
  final bool defaultShown;

  /// True for the four nutrients stored as columns on the food table.
  final bool isCore;

  /// Whether a user-set daily target makes sense for this nutrient in v1.
  ///
  /// Giving every micronutrient a goal is how a tracker becomes the wall of
  /// numbers this product is trying not to be.
  final bool goalCapable;

  /// FDC nutrient numbers this maps from, in preference order. Provenance for
  /// the Phase 5 importer; not used at runtime.
  final List<int> fdcNutrientIds;

  const NutrientDefinition({
    required this.id,
    required this.displayName,
    required this.unit,
    required this.category,
    required this.displayOrder,
    required this.defaultShown,
    required this.isCore,
    required this.goalCapable,
    required this.fdcNutrientIds,
  });

  /// Unit as shown to a user ('µg' rather than 'ug').
  String get unitSymbol => NutrientUnit.symbolFor(unit);

  @override
  String toString() => 'NutrientDefinition($id, $unit)';
}

/// The launch nutrient set: 4 core + 14 extended.
class NutrientRegistry {
  const NutrientRegistry._();

  static const List<NutrientDefinition> all = <NutrientDefinition>[
    // ── Core: columns on the food table, read on every food row ────────────
    NutrientDefinition(
      id: NutrientId.energyKcal,
      displayName: 'Calories',
      unit: NutrientUnit.kcal,
      category: NutrientCategory.energy,
      displayOrder: 10,
      defaultShown: true,
      isCore: true,
      goalCapable: true,
      // 1008 is the reported energy. 2047/2048 are Atwater-specific energies
      // present in Foundation Foods; fallbacks only, never mixed within a food.
      fdcNutrientIds: <int>[1008, 2047, 2048],
    ),
    NutrientDefinition(
      id: NutrientId.protein,
      displayName: 'Protein',
      unit: NutrientUnit.grams,
      category: NutrientCategory.macro,
      displayOrder: 20,
      defaultShown: true,
      isCore: true,
      goalCapable: true,
      fdcNutrientIds: <int>[1003],
    ),
    NutrientDefinition(
      id: NutrientId.carbohydrate,
      displayName: 'Carbohydrates',
      unit: NutrientUnit.grams,
      category: NutrientCategory.macro,
      displayOrder: 30,
      defaultShown: true,
      isCore: true,
      goalCapable: true,
      // 1005 by difference; 1050 by summation as fallback.
      fdcNutrientIds: <int>[1005, 1050],
    ),
    NutrientDefinition(
      id: NutrientId.fat,
      displayName: 'Total Fat',
      unit: NutrientUnit.grams,
      category: NutrientCategory.macro,
      displayOrder: 40,
      defaultShown: true,
      isCore: true,
      goalCapable: true,
      fdcNutrientIds: <int>[1004],
    ),

    // ── Extended ───────────────────────────────────────────────────────────
    NutrientDefinition(
      id: NutrientId.fiber,
      displayName: 'Fiber',
      unit: NutrientUnit.grams,
      category: NutrientCategory.carbComponent,
      displayOrder: 50,
      defaultShown: true,
      isCore: false,
      goalCapable: true,
      fdcNutrientIds: <int>[1079, 2033],
    ),
    NutrientDefinition(
      id: NutrientId.sugar,
      displayName: 'Sugars',
      unit: NutrientUnit.grams,
      category: NutrientCategory.carbComponent,
      displayOrder: 60,
      defaultShown: true,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[2000, 1063],
    ),
    NutrientDefinition(
      id: NutrientId.saturatedFat,
      displayName: 'Saturated Fat',
      unit: NutrientUnit.grams,
      category: NutrientCategory.lipid,
      displayOrder: 70,
      defaultShown: true,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1258],
    ),
    NutrientDefinition(
      id: NutrientId.monounsaturatedFat,
      displayName: 'Monounsaturated Fat',
      unit: NutrientUnit.grams,
      category: NutrientCategory.lipid,
      displayOrder: 80,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1292],
    ),
    NutrientDefinition(
      id: NutrientId.polyunsaturatedFat,
      displayName: 'Polyunsaturated Fat',
      unit: NutrientUnit.grams,
      category: NutrientCategory.lipid,
      displayOrder: 90,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1293],
    ),
    NutrientDefinition(
      id: NutrientId.transFat,
      displayName: 'Trans Fat',
      unit: NutrientUnit.grams,
      category: NutrientCategory.lipid,
      displayOrder: 100,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1257],
    ),
    NutrientDefinition(
      id: NutrientId.cholesterol,
      displayName: 'Cholesterol',
      unit: NutrientUnit.milligrams,
      category: NutrientCategory.lipid,
      displayOrder: 110,
      defaultShown: true,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1253],
    ),
    NutrientDefinition(
      id: NutrientId.sodium,
      displayName: 'Sodium',
      unit: NutrientUnit.milligrams,
      category: NutrientCategory.mineral,
      displayOrder: 120,
      defaultShown: true,
      isCore: false,
      goalCapable: true,
      fdcNutrientIds: <int>[1093],
    ),
    NutrientDefinition(
      id: NutrientId.potassium,
      displayName: 'Potassium',
      unit: NutrientUnit.milligrams,
      category: NutrientCategory.mineral,
      displayOrder: 130,
      defaultShown: true,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1092],
    ),
    NutrientDefinition(
      id: NutrientId.calcium,
      displayName: 'Calcium',
      unit: NutrientUnit.milligrams,
      category: NutrientCategory.mineral,
      displayOrder: 140,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1087],
    ),
    NutrientDefinition(
      id: NutrientId.iron,
      displayName: 'Iron',
      unit: NutrientUnit.milligrams,
      category: NutrientCategory.mineral,
      displayOrder: 150,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1089],
    ),
    NutrientDefinition(
      id: NutrientId.vitaminD,
      displayName: 'Vitamin D',
      unit: NutrientUnit.micrograms,
      category: NutrientCategory.vitamin,
      displayOrder: 160,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      // 1114 is already micrograms. 1110 (IU) is convertible — see
      // NutrientConversion.vitaminDIuToMicrograms.
      fdcNutrientIds: <int>[1114],
    ),
    NutrientDefinition(
      id: NutrientId.vitaminARae,
      displayName: 'Vitamin A',
      unit: NutrientUnit.micrograms,
      category: NutrientCategory.vitamin,
      displayOrder: 170,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      // 1106 (RAE) ONLY. 1104 (IU) is deliberately absent: see
      // NutrientConversion for why IU cannot be converted to RAE.
      fdcNutrientIds: <int>[1106],
    ),
    NutrientDefinition(
      id: NutrientId.vitaminC,
      displayName: 'Vitamin C',
      unit: NutrientUnit.milligrams,
      category: NutrientCategory.vitamin,
      displayOrder: 180,
      defaultShown: false,
      isCore: false,
      goalCapable: false,
      fdcNutrientIds: <int>[1162],
    ),
  ];

  static final Map<String, NutrientDefinition> _byId =
      <String, NutrientDefinition>{
        for (final definition in all) definition.id: definition,
      };

  /// The definition for [id], or null if this build does not know it.
  ///
  /// Returns null rather than throwing: a catalogue built by a newer app
  /// version may contain a nutrient this build has never heard of, and the
  /// right response is to ignore that one value, not to fail.
  static NutrientDefinition? byId(String id) => _byId[id];

  /// Whether [id] is a nutrient this build understands.
  static bool isKnown(String id) => _byId.containsKey(id);

  /// The canonical unit for [id], or null if unknown.
  static String? unitOf(String id) => _byId[id]?.unit;

  /// The four nutrients stored as columns on the food table.
  static List<NutrientDefinition> get core =>
      all.where((n) => n.isCore).toList(growable: false);

  /// Everything stored in the extended nutrient table.
  static List<NutrientDefinition> get extended =>
      all.where((n) => !n.isCore).toList(growable: false);

  /// Nutrients shown without expanding a details section.
  static List<NutrientDefinition> get defaultShown =>
      all.where((n) => n.defaultShown).toList(growable: false);

  /// Nutrients a user may set a daily target for in v1.
  static List<NutrientDefinition> get goalCapable =>
      all.where((n) => n.goalCapable).toList(growable: false);

  /// All definitions in display order.
  static List<NutrientDefinition> get inDisplayOrder =>
      List<NutrientDefinition>.of(all)
        ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
}

/// The only unit conversions Taco Tuesday performs.
///
/// There is no generic converter here and there must never be one. A generic
/// "IU to mass" helper is how vitamin A silently acquires a vitamin D
/// conversion factor and every affected food reports a wrong number that looks
/// authoritative.
class NutrientConversion {
  const NutrientConversion._();

  /// Vitamin D: exactly 40 IU per microgram, independent of the source
  /// compound. Safe, and the only automatic conversion permitted.
  static double vitaminDIuToMicrograms(double iu) => iu / 40.0;

  /// Vitamin A: **not convertible**. Always returns null.
  ///
  /// IU to µg RAE depends on the precursor: retinol converts at ×0.3,
  /// β-carotene at ×0.05, and other provitamin A carotenoids differ again.
  /// FDC records do not reliably state the composition, so any single factor
  /// would be wrong for most foods.
  ///
  /// When only IU is available the nutrient is **absent** for that food, which
  /// the domain represents as a missing value rather than a guess.
  static double? vitaminAIuToRae(double iu) => null;

  /// Ounces to grams — exact, and applied at catalogue build time so the
  /// device never converts.
  static const double gramsPerOunce = 28.349523125;

  static double ouncesToGrams(double ounces) => ounces * gramsPerOunce;
}
