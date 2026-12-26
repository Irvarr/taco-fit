// test/food/sqlite_food_repository_test.dart
//
// The repository is the only thing in the app that knows the catalogue is a
// SQLite database. These tests hold that line from both sides:
//
//   * what comes out is domain data — no rows, no integer keys, and above all
//     no serving ids, which are assigned by insertion order and shift whenever
//     a food is withdrawn upstream (lib/food/serving.dart);
//   * what goes in is user-typed text, so FTS5 operator syntax must not reach
//     the query parser and a missing nutrient must not become a zero.
//
// Ranking assertions are about ORDER, not scores. Ranking on the real catalogue
// is covered by catalog_search_quality_test.dart.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/database/catalog_database.dart';
import 'package:macro_taco/food/catalog_food.dart';
import 'package:macro_taco/food/food_search_config.dart';
import 'package:macro_taco/food/food_source.dart';
import 'package:macro_taco/food/nutrient_registry.dart';
import 'package:macro_taco/food/serving.dart';
import 'package:macro_taco/food/sqlite_food_repository.dart';

import '../support/catalog_fixture.dart';

void main() {
  late Directory directory;
  late CatalogDatabase catalog;
  late SqliteFoodRepository repository;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('taco_repo_');
    final file = CatalogFixture.write(
      '${directory.path}${Platform.pathSeparator}catalog.db',
    );
    catalog = CatalogDatabase.open(file.path);
    repository = SqliteFoodRepository(catalog);
  });

  tearDown(() {
    catalog.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  List<String> idsOf(List<dynamic> foods) =>
      foods.map((f) => f.id as String).toList();

  group('availability', () {
    test('an open catalogue is available and knows its version', () {
      expect(repository.isAvailable, isTrue);
      expect(repository.metadata.catalogVersion, CatalogFixture.version);
    });
  });

  group('search', () {
    test('finds foods by name', () async {
      final results = await repository.search('broccoli');
      expect(idsOf(results), contains(CatalogFixture.broccoliRaw));
    });

    test('stems plurals — "eggs" finds "Egg, whole, raw"', () async {
      final results = await repository.search('eggs');
      expect(idsOf(results), contains(CatalogFixture.eggWholeRaw));
    });

    test(
      'narrows as the user types, treating the last token as a prefix',
      () async {
        final results = await repository.search('brocc');
        expect(idsOf(results), contains(CatalogFixture.broccoliRaw));
      },
    );

    test('requires every token, so extra words narrow the result', () async {
      final broad = await repository.search('chicken');
      final narrow = await repository.search('chicken grilled');

      expect(broad.length, greaterThan(narrow.length));
      expect(idsOf(narrow), [CatalogFixture.chickenBreastGrilled]);
    });

    test('matches a brand that appears nowhere in the food name', () async {
      final results = await repository.search('fairlife milk');
      expect(idsOf(results), contains(CatalogFixture.fairlifeCurrent));
    });

    test('expands an alias — "ribeye" finds "rib eye"', () async {
      // Without SearchAliases this returns nothing at all: the catalogue
      // spells it as two tokens and no amount of stemming joins them.
      final results = await repository.search('ribeye');
      expect(idsOf(results), contains(CatalogFixture.ribEyeRaw));
    });

    test(
      'ranks lab-analysed generic foods above prepared-food records',
      () async {
        final results = await repository.search('chicken breast');
        final ids = idsOf(results);

        expect(ids, contains(CatalogFixture.chickenBreastRaw));
        expect(ids, contains(CatalogFixture.chickenBreastGrilled));
        expect(
          ids.indexOf(CatalogFixture.chickenBreastRaw),
          lessThan(ids.indexOf(CatalogFixture.chickenBreastGrilled)),
          reason: 'the Foundation record carries the higher source prior',
        );
      },
    );

    test('an empty or punctuation-only query returns nothing', () async {
      for (final query in ['', '   ', ',,,', '---']) {
        expect(await repository.search(query), isEmpty, reason: 'for "$query"');
      }
    });

    test('respects the requested limit', () async {
      final results = await repository.search('greek', limit: 1);
      expect(results.length, 1);
    });

    test(
      'a non-positive limit returns nothing rather than everything',
      () async {
        expect(await repository.search('chicken', limit: 0), isEmpty);
      },
    );

    test('withdrawn and archived records never appear in results', () async {
      final milk = await repository.search('milk');
      expect(idsOf(milk), isNot(contains(CatalogFixture.fairlifeWithdrawn)));
      expect(idsOf(milk), contains(CatalogFixture.fairlifeCurrent));

      final bar = await repository.search('protein bar');
      expect(idsOf(bar), isNot(contains(CatalogFixture.archivedBar)));
    });

    test(
      'FTS operator syntax typed into the search box is treated as text',
      () async {
        // Unquoted, each of these is a syntax error or a query the user did not
        // mean. None may reach the FTS parser, and none may throw.
        for (final query in [
          'chicken AND',
          'chicken OR',
          'NEAR(chicken',
          'chicken "',
          '"',
          '*',
          'chicken^2',
          'chicken:breast',
        ]) {
          expect(
            await repository.search(query),
            isA<List<CatalogFood>>(),
            reason: 'for "$query"',
          );
        }

        // Punctuation is stripped by normalisation rather than interpreted, so
        // the food is still found through it.
        expect(
          idsOf(await repository.search('chicken *')),
          contains(CatalogFixture.chickenBreastRaw),
        );
        expect(
          idsOf(await repository.search('chicken, breast!')),
          contains(CatalogFixture.chickenBreastRaw),
        );

        // Digits are kept, because real product names are full of them
        // ("Fairlife 2% Milk"). No food has both words here, so this falls
        // back to foods with either rather than showing nothing.
        expect(
          idsOf(await repository.search('chicken^2')),
          contains(CatalogFixture.chickenBreastRaw),
        );
      },
    );

    test('a query that matches nothing returns an empty list', () async {
      expect(await repository.search('zzzzzzzz'), isEmpty);
    });
  });

  group('duplicate collapsing', () {
    test('collapses near-identical branded rows to one', () async {
      // Three package sizes of one product line. A user searching for it
      // should see it once.
      final results = await repository.search('greek yogurt strawberry');
      expect(results.length, 1);
      expect(results.single.brand, 'Chobani');
    });

    test('leaves them alone when dedup is off', () async {
      final repo = SqliteFoodRepository(
        catalog,
        config: const FoodSearchConfig(dedupeEnabled: false),
      );
      final results = await repo.search('greek yogurt strawberry');
      expect(results.length, 3);
    });

    test('never collapses generic foods', () async {
      // "Chicken, breast, ... raw" and "Chicken breast, grilled" share their
      // leading words and are different foods.
      final results = await repository.search('chicken breast');
      expect(results.length, greaterThanOrEqualTo(2));
    });
  });

  group('lookup by id', () {
    test('returns a fully hydrated food', () async {
      final food = (await repository.getById(CatalogFixture.chickenBreastRaw))!;

      expect(food.name, 'Chicken, breast, boneless, skinless, raw');
      expect(food.source, FoodSource.usdaFoundation);
      expect(food.sourceRef, '331960');
      expect(food.kcalPer100, 120);
      expect(food.servings.length, 2);
      expect(food.nutrientPer100(NutrientId.potassium), 370);
      expect(food.catalogVersion, CatalogFixture.version);
    });

    test('an unknown id is null, not an error', () async {
      expect(await repository.getById('usda:branded:404'), isNull);
      expect(await repository.getById('nonsense'), isNull);
      expect(await repository.getById(''), isNull);
    });

    test(
      'getByIds keeps the requested order and drops what is missing',
      () async {
        final foods = await repository.getByIds(<String>[
          CatalogFixture.eggWholeRaw,
          'usda:branded:404',
          CatalogFixture.broccoliRaw,
        ]);

        expect(idsOf(foods), [
          CatalogFixture.eggWholeRaw,
          CatalogFixture.broccoliRaw,
        ]);
      },
    );

    test('getByIds on an empty request costs no query', () async {
      final before = repository.queryCount;
      expect(await repository.getByIds(const <String>[]), isEmpty);
      expect(repository.queryCount, before);
    });

    test('a superseded record is still resolvable by id', () async {
      // Old references must keep working; supersession hides a record from
      // search, it does not delete it.
      final food = (await repository.getById(
        CatalogFixture.fairlifeWithdrawn,
      ))!;
      expect(food.isSuperseded, isTrue);
      expect(food.supersededBy, CatalogFixture.fairlifeCurrent);
    });
  });

  group('nutrients', () {
    test('a measured zero is not the same as an unreported nutrient', () async {
      final food = (await repository.getById(CatalogFixture.chickenBreastRaw))!;

      expect(food.nutrientPer100(NutrientId.fiber), 0.0);
      expect(
        food.allNutrients.has(NutrientId.fiber),
        isTrue,
        reason: 'measured as none is data',
      );

      expect(food.nutrientPer100(NutrientId.calcium), isNull);
      expect(
        food.allNutrients.has(NutrientId.calcium),
        isFalse,
        reason: 'never reported must not read as 0',
      );
    });

    test(
      'extended nutrients survive the round trip in registry units',
      () async {
        final egg = (await repository.getById(CatalogFixture.eggWholeRaw))!;
        expect(egg.nutrientPer100(NutrientId.cholesterol), 372);
        expect(egg.nutrientPer100(NutrientId.vitaminD), 2.0);
      },
    );

    test('a food with no extended nutrients simply has none', () async {
      final food = (await repository.getById(CatalogFixture.ribEyeRaw))!;
      expect(food.extendedNutrients.isEmpty, isTrue);
      expect(food.nutrientPer100(NutrientId.protein), 22.3);
    });
  });

  group('servings', () {
    test('come back as values, carrying no database id', () async {
      final food = (await repository.getById(CatalogFixture.chickenBreastRaw))!;
      final json = food.servings.first.toJson();

      expect(json.keys, isNot(contains('id')));
      expect(json.keys, isNot(contains('food_key')));
    });

    test('the default serving comes first', () async {
      final food = (await repository.getById(CatalogFixture.chickenBreastRaw))!;
      expect(food.defaultServing!.description, 'oz');
      expect(food.servings.first.isDefault, isTrue);
    });

    test('an unknown weight stays unknown', () async {
      final food = (await repository.getById(
        CatalogFixture.yogurtUnknownServing,
      ))!;
      final serving = food.servings.single;

      expect(serving.description, 'container');
      expect(serving.grams, isNull);
      expect(serving.isConvertible, isFalse);
      expect(
        food.nutrientsForServing(serving, 1),
        isNull,
        reason: 'the honest answer, not a guessed weight',
      );
    });

    test('serving provenance survives', () async {
      final food = (await repository.getById(CatalogFixture.peanutButter))!;
      expect(food.servings.single.source, ServingSource.fdcLabel);
      expect(food.servings.single.amount, 2);
      expect(food.servings.single.grams, 32);
    });

    test('a food with no servings is fine — grams always work', () async {
      final food = (await repository.getById(CatalogFixture.ribEyeRaw))!;
      expect(food.servings, isEmpty);
      expect(
        food.nutrientsForGrams(200)[NutrientId.protein],
        closeTo(44.6, 1e-9),
      );
    });
  });

  group('barcode lookup', () {
    test('finds the current product from any GTIN spelling', () async {
      for (final spelling in <String>[
        '00811620021401',
        '0811620021401',
        '811620021401',
        '0-811620-02140-1',
      ]) {
        final food = await repository.getByBarcode(spelling);
        expect(
          food?.id,
          CatalogFixture.fairlifeCurrent,
          reason: 'failed for $spelling',
        );
      }
    });

    test(
      'two records share the GTIN; the withdrawn one is never returned',
      () async {
        final food = await repository.getByBarcode(CatalogFixture.fairlifeGtin);
        expect(food!.isSuperseded, isFalse);
      },
    );

    test('an unusable barcode finds nothing rather than throwing', () async {
      expect(await repository.getByBarcode('123'), isNull);
      expect(await repository.getByBarcode('junk'), isNull);
      expect(await repository.getByBarcode(''), isNull);
    });

    test('an unknown barcode is null', () async {
      expect(await repository.getByBarcode('00000000000017'), isNull);
    });
  });

  group('supersession', () {
    test('an old id resolves to the record that replaced it', () async {
      final current = await repository.currentVersionOf(
        CatalogFixture.fairlifeWithdrawn,
      );
      expect(current!.id, CatalogFixture.fairlifeCurrent);
    });

    test('a current record resolves to itself', () async {
      final current = await repository.currentVersionOf(
        CatalogFixture.fairlifeCurrent,
      );
      expect(current!.id, CatalogFixture.fairlifeCurrent);
    });

    test('an unknown id is null', () async {
      expect(await repository.currentVersionOf('usda:branded:404'), isNull);
    });

    test(
      'a chain pointing at a record this build lacks serves what it has',
      () async {
        final broken = _repositoryOver(<FixtureFood>[
          const FixtureFood(
            source: FoodSource.usdaBranded,
            sourceRef: '900001',
            name: 'Withdrawn Product',
            brand: 'Acme',
            kcal: 100,
            supersededBy: 'usda:branded:does_not_exist',
          ),
        ]);
        addTearDown(broken.close);

        final current = await broken.repository.currentVersionOf(
          'usda:branded:900001',
        );
        expect(current!.id, 'usda:branded:900001');
      },
    );

    test('a supersession cycle terminates instead of hanging', () async {
      final cyclic = _repositoryOver(<FixtureFood>[
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: 'a',
          name: 'Product A',
          kcal: 1,
          supersededBy: 'usda:branded:b',
        ),
        const FixtureFood(
          source: FoodSource.usdaBranded,
          sourceRef: 'b',
          name: 'Product B',
          kcal: 2,
          supersededBy: 'usda:branded:a',
        ),
      ]);
      addTearDown(cyclic.close);

      expect(
        await cyclic.repository.currentVersionOf('usda:branded:a'),
        isNotNull,
      );
    });
  });

  group('hydration cost', () {
    test('a page of results costs four queries, not one per food', () async {
      final before = repository.queryCount;
      final results = await repository.search('greek');

      expect(results.length, greaterThan(1));
      expect(
        repository.queryCount - before,
        4,
        reason: 'match + foods + servings + nutrients; more is N+1',
      );
    });

    test('getByIds hydrates a batch in three queries', () async {
      final before = repository.queryCount;
      await repository.getByIds(<String>[
        CatalogFixture.chickenBreastRaw,
        CatalogFixture.eggWholeRaw,
        CatalogFixture.broccoliRaw,
        CatalogFixture.fairlifeCurrent,
      ]);
      expect(repository.queryCount - before, 3);
    });
  });

  group('processing level', () {
    test('is null unless the catalogue actually carries one', () async {
      final generic = (await repository.getById(
        CatalogFixture.chickenBreastRaw,
      ))!;
      final branded = (await repository.getById(
        CatalogFixture.fairlifeCurrent,
      ))!;

      expect(generic.processingLevel, isNull);
      expect(branded.processingLevel, 'processed');
    });
  });
}

/// A repository over a custom food list, for cases the shared fixture cannot
/// hold (a broken supersession chain, a cycle).
_Catalog _repositoryOver(List<FixtureFood> foods) {
  final directory = Directory.systemTemp.createTempSync('taco_repo_custom_');
  final file = CatalogFixture.write(
    '${directory.path}${Platform.pathSeparator}catalog.db',
    foods: foods,
  );
  final catalog = CatalogDatabase.open(file.path);
  return _Catalog(directory, catalog, SqliteFoodRepository(catalog));
}

class _Catalog {
  final Directory directory;
  final CatalogDatabase database;
  final SqliteFoodRepository repository;

  _Catalog(this.directory, this.database, this.repository);

  void close() {
    database.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}
