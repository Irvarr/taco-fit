// test/food/food_resolution_test.dart
//
// The catalogue is disposable — replaced wholesale on every app update, and a
// food can vanish from a later USDA release. These tests cover the mechanism
// that keeps a user's references working anyway: a Hive snapshot taken when
// the reference is made, and a resolution order that never returns a bare null.
//
// The failure being prevented is a Saved Meal quietly losing an ingredient.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/food/catalog_food.dart';
import 'package:macro_taco/food/food_repository.dart';
import 'package:macro_taco/food/food_resolution.dart';
import 'package:macro_taco/food/food_resolver.dart';
import 'package:macro_taco/food/food_source.dart';
import 'package:macro_taco/food/nutrient_amounts.dart';
import 'package:macro_taco/food/nutrient_registry.dart';
import 'package:macro_taco/food/serving.dart';
import 'package:macro_taco/repositories/food_snapshot_repository.dart';

import '../support/hive_test_harness.dart';

CatalogFood food({
  String source = FoodSource.usdaBranded,
  String sourceRef = '2032443',
  String name = 'Fairlife, Ultra-Filtered Milk, 2%',
  String? brand = 'Fairlife, LLC',
  String? barcode,
  double? kcal = 51,
  String? supersededBy,
  Map<String, double>? extended,
  List<Serving>? servings,
}) {
  return CatalogFood.fromSource(
    source: source,
    sourceRef: sourceRef,
    name: name,
    brand: brand,
    barcode: barcode,
    kcalPer100: kcal,
    proteinPer100: 5.29,
    carbPer100: 2.35,
    fatPer100: 2.06,
    extendedNutrients: extended == null ? null : NutrientAmounts.from(extended),
    servings:
        servings ?? const [Serving(amount: 1, description: 'cup', grams: 240)],
    supersededBy: supersededBy,
    catalogVersion: 'test-1',
  );
}

void main() {
  late HiveTestStore store;
  late FoodSnapshotRepository snapshots;

  setUp(() async {
    store = await HiveTestStore.open();
    snapshots = FoodSnapshotRepository();
  });

  tearDown(() async {
    await store.dispose();
  });

  group('snapshot round trip', () {
    test('every field survives a write, restart and read', () async {
      final original = food(
        barcode: '00811620021401',
        extended: {NutrientId.sodium: 47.0, NutrientId.calcium: 235.0},
        servings: const [
          Serving(amount: 1, description: 'cup', grams: 240, isDefault: true),
          Serving(amount: 1, description: 'container'),
        ],
      );

      await snapshots.capture(original);
      await store.restart();

      final revived = FoodSnapshotRepository().get(original.id)!;
      expect(revived.foodId, original.id);
      expect(revived.source, original.source);
      expect(revived.name, original.name);
      expect(revived.brand, original.brand);
      expect(revived.kcalPer100, original.kcalPer100);
      expect(revived.proteinPer100, original.proteinPer100);
      expect(revived.extendedNutrients[NutrientId.sodium], 47.0);
      expect(revived.servings.length, 2);
      expect(revived.catalogVersion, 'test-1');
    });

    test('an unknown-weight serving survives as unknown', () async {
      await snapshots.capture(
        food(servings: const [Serving(amount: 1, description: 'container')]),
      );
      await store.restart();

      final revived = FoodSnapshotRepository().getAll().single;
      expect(revived.servings.single.grams, isNull);
      expect(revived.toFood().servings.single.isConvertible, isFalse);
    });

    test('rebuilds a usable food, including its source reference', () async {
      final original = food(extended: {NutrientId.sodium: 47.0});
      await snapshots.capture(original);

      final rebuilt = snapshots.get(original.id)!.toFood();

      expect(rebuilt.id, original.id);
      expect(rebuilt.sourceRef, '2032443');
      expect(rebuilt.nutrientPer100(NutrientId.sodium), 47.0);
      expect(
        rebuilt.nutrientsForGrams(200)[NutrientId.energyKcal],
        closeTo(102, 1e-9),
      );
    });

    test(
      'a nutrient the food never had stays unknown in the snapshot',
      () async {
        await snapshots.capture(food());
        final nutrients = snapshots.getAll().single.nutrients;

        expect(nutrients.has(NutrientId.energyKcal), isTrue);
        expect(nutrients.has(NutrientId.potassium), isFalse);
      },
    );
  });

  group('one snapshot per food', () {
    test('capturing the same food twice keeps a single record', () async {
      final subject = food();
      await snapshots.capture(subject);
      await snapshots.capture(subject);

      expect(snapshots.count, 1);
    });

    test('captureIfAbsent leaves an existing snapshot alone', () async {
      final original = food(name: 'Original name', kcal: 51);
      await snapshots.capture(original);

      // The catalogue later changes the food, but a snapshot the user already
      // has is a valid fallback and must not be silently rewritten.
      final changed = original.copyWith(
        name: 'Renamed upstream',
        kcalPer100: 99,
      );
      final kept = await snapshots.captureIfAbsent(changed);

      expect(kept.name, 'Original name');
      expect(snapshots.get(original.id)!.kcalPer100, 51);
      expect(snapshots.count, 1);
    });

    test('an explicit refresh does replace it', () async {
      final original = food(name: 'Original name');
      await snapshots.capture(original);

      await snapshots.capture(original.copyWith(name: 'Refreshed'));

      expect(snapshots.get(original.id)!.name, 'Refreshed');
      expect(snapshots.count, 1);
    });

    test('a snapshot does not follow later catalogue edits', () async {
      final original = food(kcal: 51);
      await snapshots.capture(original);

      // Mutating the catalogue object afterwards must not reach the snapshot.
      original.copyWith(kcalPer100: 999);

      expect(snapshots.get(original.id)!.kcalPer100, 51);
    });
  });

  group('resolution: catalogue then snapshot then unavailable', () {
    test('resolves from the live catalogue', () async {
      final subject = food();
      final resolver = FoodResolver(
        catalog: InMemoryFoodRepository([subject]),
        snapshots: snapshots,
      );

      final result = await resolver.resolve(subject.id);

      expect(result, isA<FoodResolved>());
      expect(result.foodOrNull!.name, subject.name);
      expect(result.isFromSnapshot, isFalse);
    });

    test(
      'falls back to the snapshot when the food left the catalogue',
      () async {
        final subject = food();
        await snapshots.capture(subject);

        // A later catalogue build no longer carries it.
        final resolver = FoodResolver(
          catalog: InMemoryFoodRepository(const <CatalogFood>[]),
          snapshots: snapshots,
        );

        final result = await resolver.resolve(subject.id);

        expect(result, isA<FoodFromSnapshot>());
        expect(result.isAvailable, isTrue);
        expect(result.foodOrNull!.name, subject.name);
        expect((result as FoodFromSnapshot).capturedAt, isNotNull);
      },
    );

    test('reports unavailable, carrying the id, when nothing has it', () async {
      final resolver = FoodResolver(
        catalog: InMemoryFoodRepository(const <CatalogFood>[]),
        snapshots: snapshots,
      );

      final result = await resolver.resolve('usda:branded:404');

      expect(result, isA<FoodUnavailable>());
      expect(result.isAvailable, isFalse);
      expect(
        result.foodId,
        'usda:branded:404',
        reason: 'the UI must be able to name what is missing',
      );
    });

    test('never returns a bare null for any input', () async {
      final resolver = FoodResolver(
        catalog: InMemoryFoodRepository(const <CatalogFood>[]),
        snapshots: snapshots,
      );

      for (final id in ['', 'garbage', 'usda:branded:1']) {
        expect(await resolver.resolve(id), isA<FoodResolution>());
      }
    });

    test('a degraded catalogue still resolves through snapshots', () async {
      final subject = food();
      await snapshots.capture(subject);

      final resolver = FoodResolver(
        catalog: const UnavailableFoodRepository(),
        snapshots: snapshots,
      );

      final result = await resolver.resolve(subject.id);
      expect(result, isA<FoodFromSnapshot>());
    });

    test('resolveAll preserves order', () async {
      final a = food(sourceRef: '1', name: 'A');
      final b = food(sourceRef: '2', name: 'B');
      final resolver = FoodResolver(
        catalog: InMemoryFoodRepository([a, b]),
        snapshots: snapshots,
      );

      final results = await resolver.resolveAll([b.id, 'missing', a.id]);

      expect(results.map((r) => r.foodOrNull?.name).toList(), ['B', null, 'A']);
    });

    test('rememberReference stores a fallback without overwriting', () async {
      final subject = food(name: 'First capture');
      final resolver = FoodResolver(
        catalog: InMemoryFoodRepository([subject]),
        snapshots: snapshots,
      );

      await resolver.rememberReference(subject);
      await resolver.rememberReference(subject.copyWith(name: 'Later'));

      expect(snapshots.get(subject.id)!.name, 'First capture');
    });
  });

  group('supersession', () {
    test('an old id resolves to the current record', () async {
      final old = food(
        sourceRef: '900001',
        supersededBy: 'usda:branded:900002',
      );
      final current = food(sourceRef: '900002', name: 'Fairlife 2% (current)');

      final resolver = FoodResolver(
        catalog: InMemoryFoodRepository([old, current]),
        snapshots: snapshots,
      );

      final result = await resolver.resolve(old.id);

      expect(result, isA<FoodSuperseded>());
      expect(result.foodOrNull!.id, current.id);
      expect((result as FoodSuperseded).requestedId, old.id);
    });

    test('a broken supersession chain still serves the old record', () async {
      // The replacement is missing from this build. The old record is real
      // data, so it is served rather than treated as gone.
      final orphan = food(
        sourceRef: '900001',
        supersededBy: 'usda:branded:does_not_exist',
      );

      final resolver = FoodResolver(
        catalog: InMemoryFoodRepository([orphan]),
        snapshots: snapshots,
      );

      final result = await resolver.resolve(orphan.id);

      expect(result.isAvailable, isTrue);
      expect(result.foodOrNull!.id, orphan.id);
    });

    test('a supersession cycle terminates instead of hanging', () async {
      final a = food(sourceRef: 'a', supersededBy: 'usda:branded:b');
      final b = food(sourceRef: 'b', supersededBy: 'usda:branded:a');

      final repo = InMemoryFoodRepository([a, b]);

      expect(await repo.currentVersionOf(a.id), isNotNull);
    });

    test('superseded records are excluded from search', () async {
      final old = food(
        sourceRef: '900001',
        name: 'Fairlife Milk',
        supersededBy: 'usda:branded:900002',
      );
      final current = food(sourceRef: '900002', name: 'Fairlife Milk');
      final repo = InMemoryFoodRepository([old, current]);

      final results = await repo.search('fairlife milk');

      expect(results.length, 1);
      expect(results.single.id, current.id);
    });
  });

  group('barcode lookup', () {
    test('finds a product by any GTIN spelling', () async {
      final subject = food(barcode: '00811620021401');
      final repo = InMemoryFoodRepository([subject]);

      for (final spelling in [
        '00811620021401',
        '0811620021401',
        '811620021401',
        '0-811620-02140-1',
      ]) {
        final found = await repo.getByBarcode(spelling);
        expect(found?.id, subject.id, reason: 'failed for $spelling');
      }
    });

    test('an unusable barcode finds nothing rather than throwing', () async {
      final repo = InMemoryFoodRepository([food(barcode: '00811620021401')]);
      expect(await repo.getByBarcode('123'), isNull);
      expect(await repo.getByBarcode('junk'), isNull);
    });
  });
}
