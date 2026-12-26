// test/database/catalog_schema_test.dart
//
// The schema is a contract between three things that never run together: the
// app that reads the catalogue, the offline pipeline that writes it, and the
// tests. These assertions keep them from drifting.
//
// Phase 4A does not open a database — that is Phase 4B — so this checks the
// DDL's declared shape rather than executing it.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/database/catalog_schema.dart';
import 'package:macro_taco/database/schema_migrations.dart';
import 'package:macro_taco/food/nutrient_registry.dart';

void main() {
  group('tables', () {
    test('declares every table the architecture requires', () {
      expect(
        CatalogSchema.tables,
        containsAll(<String>[
          'catalog_meta',
          'nutrient',
          'food',
          'serving',
          'food_nutrient',
          'food_fts',
        ]),
      );
    });

    test('every declared food column appears in the DDL', () {
      for (final column in CatalogSchema.foodColumns) {
        expect(
          CatalogSchema.createFood,
          contains(column),
          reason: 'food.$column declared but missing from DDL',
        );
      }
    });

    test('every declared serving column appears in the DDL', () {
      for (final column in CatalogSchema.servingColumns) {
        expect(CatalogSchema.createServing, contains(column));
      }
    });

    test('every declared nutrient column appears in the DDL', () {
      for (final column in CatalogSchema.nutrientColumns) {
        expect(CatalogSchema.createNutrient, contains(column));
      }
    });
  });

  group('identity: public string id vs internal integer key', () {
    test('food carries both, and the public id is unique', () {
      expect(
        CatalogSchema.createFood,
        contains('key              INTEGER PRIMARY KEY'),
      );
      expect(
        CatalogSchema.createFood,
        contains('id               TEXT NOT NULL UNIQUE'),
      );
    });

    test('the nutrient join table uses INTEGER keys, not TEXT', () {
      // Measured: TEXT keys cost 59% of this table and 31% of the catalogue.
      expect(
        CatalogSchema.createFoodNutrient,
        contains('food_key     INTEGER'),
      );
      expect(
        CatalogSchema.createFoodNutrient,
        contains('nutrient_key INTEGER'),
      );
      expect(
        CatalogSchema.createFoodNutrient,
        isNot(contains('food_id TEXT')),
        reason: 'the public string id must not be the join key',
      );
    });

    test('the nutrient table is WITHOUT ROWID', () {
      // A pure composite-key lookup table; the implicit rowid index is dead
      // weight on the largest table in the database.
      expect(CatalogSchema.createFoodNutrient, contains('WITHOUT ROWID'));
      expect(
        CatalogSchema.createFoodNutrient,
        contains('PRIMARY KEY (food_key, nutrient_key)'),
      );
    });

    test('servings join by integer key, and the DDL warns about their ids', () {
      expect(CatalogSchema.createServing, contains('food_key    INTEGER'));
      expect(
        CatalogSchema.createServing.toLowerCase(),
        contains('not stable'),
        reason: 'the instability of serving.id must be documented in place',
      );
    });
  });

  group('core nutrient columns', () {
    test('the four core nutrients are columns on food', () {
      for (final column in ['kcal_100', 'protein_100', 'carb_100', 'fat_100']) {
        expect(CatalogSchema.createFood, contains(column));
      }
    });

    test('fiber is not a food column', () {
      // Phase 3 moved it to extended: frequently absent on branded data and
      // not shown per search row.
      expect(CatalogSchema.createFood, isNot(contains('fiber')));
    });

    test('the DDL columns match the registry core set', () {
      expect(NutrientRegistry.core.length, 4);
      const columnFor = <String, String>{
        NutrientId.energyKcal: 'kcal_100',
        NutrientId.protein: 'protein_100',
        NutrientId.carbohydrate: 'carb_100',
        NutrientId.fat: 'fat_100',
      };
      for (final nutrient in NutrientRegistry.core) {
        expect(
          CatalogSchema.createFood,
          contains(columnFor[nutrient.id]),
          reason: 'no column for core nutrient ${nutrient.id}',
        );
      }
    });
  });

  group('supersession and archival', () {
    test('food records supersession and archival state', () {
      expect(CatalogSchema.createFood, contains('superseded_by    TEXT'));
      expect(CatalogSchema.createFood, contains('archived         INTEGER'));
    });

    test('nullable barcode, indexed partially', () {
      expect(CatalogSchema.createFood, contains('barcode          TEXT'));
      expect(
        CatalogSchema.createIndexes.join('\n'),
        contains('idx_food_barcode'),
      );
      expect(
        CatalogSchema.createIndexes.join('\n'),
        contains('WHERE barcode IS NOT NULL'),
        reason: 'only branded foods carry one; a full index is mostly empty',
      );
    });

    test('processing level is a nullable column', () {
      expect(CatalogSchema.createFood, contains('processing_level TEXT'));
      expect(
        CatalogSchema.createFood,
        isNot(contains('processing_level TEXT NOT NULL')),
      );
    });
  });

  group('full text search', () {
    test('uses FTS5 with external content', () {
      expect(CatalogSchema.createFoodFts, contains('USING fts5'));
      expect(CatalogSchema.createFoodFts, contains("content='food'"));
      expect(CatalogSchema.createFoodFts, contains("content_rowid='key'"));
    });

    test('uses the porter tokenizer', () {
      expect(CatalogSchema.ftsTokenizer, contains('porter'));
      expect(CatalogSchema.ftsTokenizer, contains('remove_diacritics'));
      expect(CatalogSchema.createFoodFts, contains(CatalogSchema.ftsTokenizer));
    });

    test('indexes only the search text, never nutrition values', () {
      expect(CatalogSchema.createFoodFts, contains('search_name'));
      for (final numeric in [
        'kcal_100',
        'protein_100',
        'carb_100',
        'fat_100',
      ]) {
        expect(CatalogSchema.createFoodFts, isNot(contains(numeric)));
      }
    });
  });

  group('catalogue metadata', () {
    test('declares the keys a catalogue must carry', () {
      expect(
        CatalogSchema.requiredMetaKeys,
        containsAll(<String>[
          'catalog_schema_version',
          'catalog_version',
          'fdc_release',
          'built_at',
        ]),
      );
    });

    test('catalogue schema version is separate from the Hive one', () {
      // Conflating them is how a food-data change would appear to demand a
      // user-data migration.
      expect(CatalogSchema.schemaVersion, isPositive);
      expect(SchemaMigrations.currentVersion, isPositive);
      expect(
        CatalogSchema.metaSchemaVersion,
        isNot(SchemaMigrations.versionKey),
      );
    });
  });

  group('create statements', () {
    test('include every table and index, tables first', () {
      const statements = CatalogSchema.createStatements;

      expect(statements, contains(CatalogSchema.createFood));
      expect(statements, contains(CatalogSchema.createFoodNutrient));
      expect(statements, contains(CatalogSchema.createFoodFts));
      for (final index in CatalogSchema.createIndexes) {
        expect(statements, contains(index));
      }

      final foodIndex = statements.indexOf(CatalogSchema.createFood);
      final firstIndexStatement = statements.indexOf(
        CatalogSchema.createIndexes.first,
      );
      expect(foodIndex, lessThan(firstIndexStatement));
    });

    test('the FTS index is populated from the food table by key', () {
      expect(CatalogSchema.populateFts, contains('food_fts'));
      expect(CatalogSchema.populateFts, contains('key'));
    });
  });

  group('search text normalisation', () {
    test('folds case, accents and punctuation', () {
      expect(CatalogSchema.normalizeSearchText('Café Latte'), 'cafe latte');
      expect(
        CatalogSchema.normalizeSearchText('Coca-Cola, Classic'),
        'coca cola classic',
      );
      expect(
        CatalogSchema.normalizeSearchText('Jalapeño   Poppers'),
        'jalapeno poppers',
      );
    });

    test('keeps digits, which appear in real product names', () {
      expect(
        CatalogSchema.normalizeSearchText('Fairlife 2% Milk'),
        'fairlife 2 milk',
      );
    });

    test('collapses whitespace and trims', () {
      expect(CatalogSchema.normalizeSearchText('  a   b  '), 'a b');
      expect(CatalogSchema.normalizeSearchText(''), '');
    });

    test('is idempotent', () {
      const raw = 'Chicken, breast — RAW (100g)';
      final once = CatalogSchema.normalizeSearchText(raw);
      expect(CatalogSchema.normalizeSearchText(once), once);
    });
  });
}
