// test/support/catalog_fixture.dart
//
// A real catalogue file, production-shaped, small enough to build per test.
//
// It is written with CatalogSchema's own DDL, so it cannot drift from what the
// app expects, and it deliberately contains the awkward cases rather than
// clean ones:
//
//   * all four USDA datasets, so source priors actually differ
//   * a withdrawn record superseded by its replacement
//   * two records carrying the SAME GTIN (the reason supersession exists)
//   * a food with several servings, including one whose weight is unknown
//   * a nutrient measured as zero, and a nutrient simply not reported
//   * processing_level null almost everywhere, set on exactly one food
//   * "rib eye", which only matches "ribeye" through the alias table
//   * three near-identical branded rows, which dedup must collapse
//   * an archived food, which must stay resolvable but never be searchable
//
// The builder also produces deliberately broken catalogues — wrong schema
// version, unpopulated index, missing tables — because the installer's job is
// to refuse those without losing the catalogue already installed.

import 'dart:io';
import 'dart:typed_data';

import 'package:macro_taco/database/catalog_metadata.dart';
import 'package:macro_taco/database/catalog_schema.dart';
import 'package:macro_taco/food/food_source.dart';
import 'package:macro_taco/food/nutrient_registry.dart';
import 'package:macro_taco/food/serving.dart';
import 'package:sqlite3/sqlite3.dart';

/// One food as it goes into the fixture.
class FixtureFood {
  final String source;
  final String sourceRef;
  final String name;
  final String? brand;
  final String? category;
  final String? barcode;
  final double? kcal;
  final double? protein;
  final double? carb;
  final double? fat;
  final Map<String, double> extended;
  final List<Serving> servings;
  final String? processingLevel;
  final String? supersededBy;
  final bool archived;

  const FixtureFood({
    required this.source,
    required this.sourceRef,
    required this.name,
    this.brand,
    this.category,
    this.barcode,
    this.kcal,
    this.protein,
    this.carb,
    this.fat,
    this.extended = const <String, double>{},
    this.servings = const <Serving>[],
    this.processingLevel,
    this.supersededBy,
    this.archived = false,
  });

  String get id => '${_namespace(source)}:$sourceRef';

  static String _namespace(String source) {
    switch (source) {
      case FoodSource.usdaFoundation:
        return 'usda:foundation';
      case FoodSource.usdaSrLegacy:
        return 'usda:sr_legacy';
      case FoodSource.usdaFndds:
        return 'usda:fndds';
      case FoodSource.usdaBranded:
        return 'usda:branded';
      default:
        return source;
    }
  }
}

/// Builds catalogue files for tests.
class CatalogFixture {
  const CatalogFixture._();

  static const String version = 'fixture-1';
  static const String fdcRelease = '2026-04-fixture';

  // Ids the tests assert on, named so a failure message says what broke.
  static const String chickenBreastRaw = 'usda:foundation:331960';
  static const String eggWholeRaw = 'usda:sr_legacy:748967';
  static const String ribEyeRaw = 'usda:sr_legacy:168608';
  static const String chickenBreastGrilled = 'usda:fndds:2262079';
  static const String broccoliRaw = 'usda:foundation:747447';
  static const String fairlifeCurrent = 'usda:branded:2032443';
  static const String fairlifeWithdrawn = 'usda:branded:1932443';
  static const String yogurtUnknownServing = 'usda:branded:2100001';
  static const String peanutButter = 'usda:branded:2200001';
  static const String archivedBar = 'usda:branded:2300001';
  static const String fairlifeGtin = '00811620021401';

  /// Foods every fixture carries unless the caller supplies its own list.
  static List<FixtureFood> get foods => <FixtureFood>[
        // Lab-analysed generic. Fiber is a MEASURED ZERO; calcium is simply
        // not reported. The repository must keep those distinguishable.
        const FixtureFood(
          source: FoodSource.usdaFoundation,
          sourceRef: '331960',
          name: 'Chicken, breast, boneless, skinless, raw',
          category: 'Poultry Products',
          kcal: 120,
          protein: 22.5,
          carb: 0,
          fat: 2.62,
          extended: <String, double>{
            NutrientId.fiber: 0.0,
            NutrientId.sodium: 45.0,
            NutrientId.potassium: 370.0,
          },
          servings: <Serving>[
            Serving(amount: 1, description: 'breast', grams: 174),
            Serving(amount: 3, description: 'oz', grams: 85, isDefault: true),
          ],
        ),
        const FixtureFood(
          source: FoodSource.usdaSrLegacy,
          sourceRef: '748967',
          name: 'Egg, whole, raw, fresh',
          category: 'Dairy and Egg Products',
          kcal: 143,
          protein: 12.56,
          carb: 0.72,
          fat: 9.51,
          extended: <String, double>{
            NutrientId.cholesterol: 372.0,
            NutrientId.vitaminD: 2.0,
            NutrientId.sodium: 142.0,
          },
          servings: <Serving>[
            Serving(amount: 1, description: 'large egg', grams: 50),
          ],
        ),
        // Only reachable from the query "ribeye" via SearchAliases.
        const FixtureFood(
          source: FoodSource.usdaSrLegacy,
          sourceRef: '168608',
          name: 'Beef, rib eye steak, boneless, separable lean only, raw',
          category: 'Beef Products',
          kcal: 143,
          protein: 22.3,
          carb: 0,
          fat: 5.4,
        ),
        const FixtureFood(
          source: FoodSource.usdaFndds,
          sourceRef: '2262079',
          name: 'Chicken breast, grilled, no sauce',
          category: 'Chicken, whole pieces',
          kcal: 187,
          protein: 29.8,
          carb: 0,
          fat: 6.7,
        ),
        const FixtureFood(
          source: FoodSource.usdaFoundation,
          sourceRef: '747447',
          name: 'Broccoli, raw',
          category: 'Vegetables and Vegetable Products',
          kcal: 34,
          protein: 2.82,
          carb: 6.64,
          fat: 0.37,
          extended: <String, double>{
            NutrientId.fiber: 2.6,
            NutrientId.vitaminC: 89.2,
          },
          servings: <Serving>[
            Serving(amount: 1, description: 'cup chopped', grams: 91),
          ],
        ),
        // The current record for GTIN 00811620021401.
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '2032443',
          name: 'Ultra-Filtered Milk, 2% Reduced Fat',
          brand: 'Fairlife, LLC',
          category: 'Milk',
          barcode: fairlifeGtin,
          kcal: 51,
          protein: 5.29,
          carb: 2.35,
          fat: 2.06,
          extended: <String, double>{
            NutrientId.sodium: 47.0,
            NutrientId.calcium: 235.0,
          },
          servings: <Serving>[
            Serving(
              amount: 1,
              description: 'cup',
              grams: 240,
              isDefault: true,
              source: ServingSource.fdcLabel,
            ),
          ],
          processingLevel: 'processed',
        ),
        // An earlier submission of the SAME product: same GTIN, withdrawn.
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '1932443',
          name: 'Ultra Filtered Milk 2%',
          brand: 'Fairlife, LLC',
          barcode: fairlifeGtin,
          kcal: 50,
          protein: 5.2,
          carb: 2.4,
          fat: 2.1,
          supersededBy: fairlifeCurrent,
        ),
        // "1 container" with no published weight: unconvertible, on purpose.
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '2100001',
          name: 'Greek Yogurt, Plain, Nonfat',
          brand: 'Chobani',
          barcode: '00894700010045',
          kcal: 59,
          protein: 10.3,
          carb: 3.6,
          fat: 0.4,
          servings: <Serving>[
            Serving(
              amount: 1,
              description: 'container',
              source: ServingSource.fdcLabel,
            ),
          ],
        ),
        // Three near-identical rows for one product line: dedup fodder.
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '2100002',
          name: 'Greek Yogurt, Strawberry, 5.3 oz',
          brand: 'Chobani',
          kcal: 87,
          protein: 8.8,
          carb: 12.3,
          fat: 0.0,
        ),
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '2100003',
          name: 'Greek Yogurt, Strawberry, 32 oz',
          brand: 'Chobani',
          kcal: 87,
          protein: 8.8,
          carb: 12.3,
          fat: 0.0,
        ),
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '2100004',
          name: 'Greek Yogurt, Strawberry, 4 pack',
          brand: 'Chobani',
          kcal: 87,
          protein: 8.8,
          carb: 12.3,
          fat: 0.0,
        ),
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '2200001',
          name: 'Peanut Butter, Creamy',
          brand: 'Jif',
          kcal: 588,
          protein: 22.5,
          carb: 22.3,
          fat: 50.4,
          servings: <Serving>[
            Serving(
              amount: 2,
              description: 'tbsp',
              grams: 32,
              isDefault: true,
              source: ServingSource.fdcLabel,
            ),
          ],
        ),
        // Archival is a visibility state, not a deletion.
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: '2300001',
          name: 'Protein Bar, Discontinued Flavour',
          brand: 'Chobani',
          kcal: 380,
          protein: 20.0,
          carb: 40.0,
          fat: 12.0,
          archived: true,
        ),
      ];

  /// Writes a catalogue to [path] and returns the file.
  ///
  /// The defaults produce a valid, current catalogue. The named options exist
  /// to produce the specific broken shapes the installer must reject.
  static File write(
    String path, {
    String catalogVersion = version,
    int? schemaVersion,
    String? ftsTokenizer = CatalogSchema.ftsTokenizer,
    bool populateFts = true,
    List<FixtureFood>? foods,
    bool includeMeta = true,
  }) {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
    file.parent.createSync(recursive: true);

    final db = sqlite3.open(path);
    try {
      for (final statement in CatalogSchema.createStatements) {
        db.execute(statement);
      }
      // One transaction, prepared statements: a perf fixture writes tens of
      // thousands of rows and a commit per row would dominate the test run.
      db.execute('BEGIN');
      _writeNutrients(db);
      _writeFoods(db, foods ?? CatalogFixture.foods, catalogVersion);
      db.execute('COMMIT');
      if (populateFts) db.execute(CatalogSchema.populateFts);
      if (includeMeta) {
        _writeMeta(
          db,
          CatalogMetadata(
            schemaVersion: schemaVersion ?? CatalogSchema.schemaVersion,
            catalogVersion: catalogVersion,
            fdcRelease: fdcRelease,
            builtAt: DateTime.utc(2026, 4, 1),
            ftsTokenizer: ftsTokenizer,
            foodCount: (foods ?? CatalogFixture.foods).length,
          ),
        );
      }
    } finally {
      db.close();
    }
    return file;
  }

  /// The same catalogue as raw bytes, for installing from memory.
  static Uint8List bytes({
    String catalogVersion = version,
    int? schemaVersion,
    String? ftsTokenizer = CatalogSchema.ftsTokenizer,
    bool populateFts = true,
    List<FixtureFood>? foods,
    bool includeMeta = true,
  }) {
    final directory = Directory.systemTemp.createTempSync('taco_fixture_');
    try {
      final file = write(
        '${directory.path}${Platform.pathSeparator}build.db',
        catalogVersion: catalogVersion,
        schemaVersion: schemaVersion,
        ftsTokenizer: ftsTokenizer,
        populateFts: populateFts,
        foods: foods,
        includeMeta: includeMeta,
      );
      return file.readAsBytesSync();
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  static void _writeNutrients(Database db) {
    const registry = NutrientRegistry.all;
    for (var i = 0; i < registry.length; i++) {
      final nutrient = registry[i];
      db.execute(
        'INSERT INTO nutrient (key, id, display_name, unit, category, '
        'display_order, default_shown, fdc_nutrient_ids) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          i + 1,
          nutrient.id,
          nutrient.displayName,
          nutrient.unit,
          nutrient.category,
          nutrient.displayOrder,
          nutrient.defaultShown ? 1 : 0,
          nutrient.fdcNutrientIds.join(','),
        ],
      );
    }
  }

  static void _writeFoods(
    Database db,
    List<FixtureFood> foods,
    String catalogVersion,
  ) {
    final nutrientKeys = <String, int>{
      for (var i = 0; i < NutrientRegistry.all.length; i++)
        NutrientRegistry.all[i].id: i + 1,
    };

    final insertFood = db.prepare(
      'INSERT INTO food (key, id, source, source_ref, name, search_name, '
      'brand, category, barcode, base_unit, kcal_100, protein_100, '
      'carb_100, fat_100, processing_level, data_quality, archived, '
      'superseded_by, catalog_version) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    );
    final insertServing = db.prepare(
      'INSERT INTO serving (food_key, description, amount, grams, '
      'is_default, source) VALUES (?, ?, ?, ?, ?, ?)',
    );
    final insertNutrient = db.prepare(
      'INSERT INTO food_nutrient (food_key, nutrient_key, amount) '
      'VALUES (?, ?, ?)',
    );

    for (var i = 0; i < foods.length; i++) {
      final food = foods[i];
      final key = i + 1;
      insertFood.execute(
        <Object?>[
          key,
          food.id,
          food.source,
          food.sourceRef,
          food.name,
          // Brand is part of the indexed text, matching the Phase 2 build:
          // "fairlife milk" has to find a food whose name says neither.
          CatalogSchema.normalizeSearchText('${food.name} ${food.brand ?? ''}'),
          food.brand,
          food.category,
          food.barcode,
          'g',
          food.kcal,
          food.protein,
          food.carb,
          food.fat,
          food.processingLevel,
          FoodSource.rankingPriorFor(food.source),
          food.archived ? 1 : 0,
          food.supersededBy,
          catalogVersion,
        ],
      );

      for (final serving in food.servings) {
        insertServing.execute(<Object?>[
          key,
          serving.description,
          serving.amount,
          serving.grams,
          serving.isDefault ? 1 : 0,
          serving.source,
        ]);
      }

      food.extended.forEach((nutrientId, amount) {
        final nutrientKey = nutrientKeys[nutrientId];
        if (nutrientKey == null) return;
        insertNutrient.execute(<Object?>[key, nutrientKey, amount]);
      });
    }

    insertFood.close();
    insertServing.close();
    insertNutrient.close();
  }

  static void _writeMeta(Database db, CatalogMetadata metadata) {
    metadata.toMap().forEach((key, value) {
      db.execute(
        'INSERT INTO catalog_meta (key, value) VALUES (?, ?)',
        <Object?>[key, value],
      );
    });
  }
}
