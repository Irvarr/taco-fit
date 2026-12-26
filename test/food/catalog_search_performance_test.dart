// test/food/catalog_search_performance_test.dart
//
// Search has to feel instant while someone is typing, and the shape of the
// query — FTS5 MATCH, then a bounded candidate fetch, then ranking in Dart —
// is what makes that possible. This measures it against a catalogue the size
// the real one is expected to be, so a regression that turns the FTS query
// into a table scan is visible rather than merely suspected.
//
// HOST MEASUREMENT. These numbers come from the machine running the test
// suite, not from a phone. A mid-range Android device is materially slower;
// Phase 2 measured a device factor it could not verify either. The assertion
// thresholds are therefore deliberately loose — they catch an algorithmic
// regression, not a few milliseconds of drift — and the printed medians are
// the actual deliverable. See docs/food_catalog_runtime.md.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/database/catalog_database.dart';
import 'package:macro_taco/food/food_source.dart';
import 'package:macro_taco/food/nutrient_registry.dart';
import 'package:macro_taco/food/serving.dart';
import 'package:macro_taco/food/sqlite_food_repository.dart';

import '../support/catalog_fixture.dart';

/// Roughly the branded curation target from Phase 2's build config.
const int _foodCount = 50000;

void main() {
  late Directory directory;
  late CatalogDatabase catalog;
  late SqliteFoodRepository repository;
  late int fileSizeBytes;

  setUpAll(() {
    directory = Directory.systemTemp.createTempSync('taco_perf_');
    final path = '${directory.path}${Platform.pathSeparator}catalog.db';

    final built = Stopwatch()..start();
    final file = CatalogFixture.write(path, foods: _syntheticFoods());
    built.stop();

    fileSizeBytes = file.lengthSync();
    catalog = CatalogDatabase.open(file.path);
    repository = SqliteFoodRepository(catalog);

    // ignore: avoid_print
    print(
      '[perf] built $_foodCount foods in ${built.elapsedMilliseconds}ms, '
      '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB on disk',
    );
  });

  tearDownAll(() {
    catalog.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<double> medianMillis(String query) async {
    await repository.search(query); // warm
    final samples = <double>[];
    for (var i = 0; i < 15; i++) {
      final watch = Stopwatch()..start();
      await repository.search(query);
      watch.stop();
      samples.add(watch.elapsedMicroseconds / 1000.0);
    }
    samples.sort();
    return samples[samples.length ~/ 2];
  }

  test(
    'a full page of results is fast on a catalogue-sized database',
    () async {
      final measurements = <String, double>{};
      for (final query in <String>[
        'chicken',
        'chicken breast',
        'ch', // the shortest prefix a user can type and mean something
        'greek yogurt',
        'ribeye', // goes through the alias expansion
        'organic',
      ]) {
        measurements[query] = await medianMillis(query);
      }

      for (final entry in measurements.entries) {
        // ignore: avoid_print
        print(
          '[perf] "${entry.key}" '
          '${entry.value.toStringAsFixed(2)}ms median (host)',
        );
      }

      final worst = measurements.values.reduce((a, b) => a > b ? a : b);
      expect(
        worst,
        lessThan(150),
        reason:
            'a query this slow on the host means the FTS index is not being '
            'used; measurements: $measurements',
      );
    },
  );

  test('lookup by id does not scan', () async {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 200; i++) {
      await repository.getById('usda:branded:${3000000 + i}');
    }
    watch.stop();
    final perLookup = watch.elapsedMicroseconds / 200000.0;

    // ignore: avoid_print
    print('[perf] getById ${perLookup.toStringAsFixed(3)}ms each (host)');
    expect(perLookup, lessThan(5));
  });

  test('barcode lookup uses the partial index', () async {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 200; i++) {
      await repository.getByBarcode('0000${(2000000 + i)}');
    }
    watch.stop();
    final perLookup = watch.elapsedMicroseconds / 200000.0;

    // ignore: avoid_print
    print('[perf] getByBarcode ${perLookup.toStringAsFixed(3)}ms each (host)');
    expect(perLookup, lessThan(5));
  });
}

/// A catalogue-shaped corpus: mostly branded rows with repetitive names, a
/// minority of generic foods, and servings and nutrients on a realistic
/// fraction of them.
List<FixtureFood> _syntheticFoods() {
  const generics = <String>[
    'Chicken, breast, raw',
    'Chicken, thigh, raw',
    'Beef, rib eye steak, raw',
    'Egg, whole, raw',
    'Broccoli, raw',
    'Rice, white, long-grain, cooked',
    'Greek yogurt, plain, nonfat',
    'Almonds, raw',
  ];
  const brands = <String>[
    'Chobani',
    'Fairlife, LLC',
    'Kirkland Signature',
    'Trader Joe\'s',
    'Great Value',
    'Kellogg\'s',
    'General Mills',
  ];
  const products = <String>[
    'Greek Yogurt, Strawberry',
    'Organic Whole Milk',
    'Chicken Breast Strips, Grilled',
    'Protein Bar, Chocolate',
    'Cereal, Honey Nut',
    'Peanut Butter, Creamy',
    'Cheddar Cheese, Sharp',
  ];

  final foods = <FixtureFood>[];
  for (var i = 0; i < _foodCount; i++) {
    // One in fifty is a generic lab-analysed food, which is roughly the ratio
    // Phase 2 measured after branded curation.
    if (i % 50 == 0) {
      foods.add(
        FixtureFood(
          source: i % 100 == 0
              ? FoodSource.usdaFoundation
              : FoodSource.usdaSrLegacy,
          sourceRef: '${1000000 + i}',
          name: '${generics[i % generics.length]} (variant ${i ~/ 50})',
          category: 'Generic',
          kcal: 100 + (i % 300).toDouble(),
          protein: (i % 30).toDouble(),
          carb: (i % 60).toDouble(),
          fat: (i % 20).toDouble(),
          extended: <String, double>{
            NutrientId.sodium: (i % 500).toDouble(),
            NutrientId.fiber: (i % 9).toDouble(),
          },
          servings: const <Serving>[
            Serving(amount: 1, description: 'cup', grams: 240, isDefault: true),
          ],
        ),
      );
      continue;
    }

    final brand = brands[i % brands.length];
    foods.add(
      FixtureFood(
        source: FoodSource.usdaBranded,
        sourceRef: '${3000000 + i}',
        name:
            '${products[i % products.length]}, '
            '${(i % 40) + 1} oz, pack ${i % 7}',
        brand: brand,
        category: 'Branded',
        barcode: '0000${2000000 + i}',
        kcal: 50 + (i % 400).toDouble(),
        protein: (i % 25).toDouble(),
        carb: (i % 70).toDouble(),
        fat: (i % 30).toDouble(),
        extended: i % 3 == 0
            ? <String, double>{NutrientId.sodium: (i % 900).toDouble()}
            : const <String, double>{},
        servings: i % 2 == 0
            ? const <Serving>[
                Serving(
                  amount: 1,
                  description: 'container',
                  source: ServingSource.fdcLabel,
                ),
              ]
            : const <Serving>[],
      ),
    );
  }
  return foods;
}
