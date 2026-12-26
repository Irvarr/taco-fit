// test/food/serving_and_food_test.dart
//
// Servings must stay value-based: Phase 3 demonstrated that catalogue serving
// row ids shift when a food is withdrawn upstream, so a durable reference
// holding an id would silently resolve to a different food's serving.
//
// And "1 container" with no known weight must stay unconvertible. Guessing a
// gram value produces confident, wrong calories.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/food/catalog_food.dart';
import 'package:macro_taco/food/food_source.dart';
import 'package:macro_taco/food/nutrient_amounts.dart';
import 'package:macro_taco/food/nutrient_registry.dart';
import 'package:macro_taco/food/serving.dart';

CatalogFood buildFood({
  String source = FoodSource.usdaSrLegacy,
  String sourceRef = '171077',
  String name = 'Chicken, breast, raw',
  String? brand,
  String? barcode,
  double? kcal = 120,
  double? protein = 22.5,
  double? carb = 0,
  double? fat = 2.62,
  Map<String, double>? extended,
  List<Serving>? servings,
  String? processingLevel,
  String? supersededBy,
  bool archived = false,
}) {
  return CatalogFood.fromSource(
    source: source,
    sourceRef: sourceRef,
    name: name,
    brand: brand,
    barcode: barcode,
    kcalPer100: kcal,
    proteinPer100: protein,
    carbPer100: carb,
    fatPer100: fat,
    extendedNutrients: extended == null ? null : NutrientAmounts.from(extended),
    servings: servings,
    processingLevel: processingLevel,
    supersededBy: supersededBy,
    archived: archived,
  );
}

void main() {
  group('serving gram equivalence', () {
    test('a known conversion scales', () {
      const cup = Serving(amount: 1, description: 'cup', grams: 240);

      expect(cup.isConvertible, isTrue);
      expect(cup.gramsFor(1), 240);
      expect(cup.gramsFor(2.5), closeTo(600, 1e-9));
    });

    test('an unknown conversion stays unknown', () {
      const container = Serving(amount: 1, description: 'container');

      expect(container.isConvertible, isFalse);
      expect(container.grams, isNull);
      expect(
        container.gramsFor(1),
        isNull,
        reason: 'must not invent a weight for an unmeasured serving',
      );
    });

    test('a zero gram equivalent is not convertible', () {
      const broken = Serving(amount: 1, description: 'piece', grams: 0);
      expect(broken.isConvertible, isFalse);
    });

    test('grams are always a valid fallback', () {
      const fallback = Serving.grams(100);

      expect(fallback.isConvertible, isTrue);
      expect(fallback.gramsFor(1), 100);
      expect(fallback.source, ServingSource.grams);
    });

    test('labels read naturally', () {
      expect(const Serving(amount: 1, description: 'cup').label, '1 cup');
      expect(const Serving(amount: 2, description: 'tbsp').label, '2 tbsp');
      expect(const Serving(amount: 1.5, description: 'oz').label, '1.5 oz');
    });
  });

  group('servings are values, not rows', () {
    test('equality is by value', () {
      const a = Serving(amount: 1, description: 'cup', grams: 240);
      const b = Serving(amount: 1, description: 'cup', grams: 240);
      const different = Serving(amount: 1, description: 'cup', grams: 250);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(different));
    });

    test('a serving with unknown grams differs from one with grams', () {
      const unknown = Serving(amount: 1, description: 'container');
      const known = Serving(amount: 1, description: 'container', grams: 170);
      expect(unknown, isNot(known));
    });

    test('serialization carries no database id', () {
      const cup = Serving(amount: 1, description: 'cup', grams: 240);
      final json = cup.toJson();

      // The whole point: nothing here is tied to catalogue row order.
      expect(json.keys, isNot(contains('id')));
      expect(
        json.keys,
        unorderedEquals([
          'amount',
          'description',
          'grams',
          'isDefault',
          'source',
        ]),
      );
    });

    test('round-trips through JSON, preserving unknown grams', () {
      const withGrams = Serving(amount: 1, description: 'cup', grams: 240);
      const withoutGrams = Serving(amount: 1, description: 'container');

      expect(Serving.fromJson(withGrams.toJson()), withGrams);

      final revived = Serving.fromJson(withoutGrams.toJson());
      expect(revived, withoutGrams);
      expect(revived!.grams, isNull, reason: 'unknown must survive the trip');
    });

    test('malformed JSON returns null instead of throwing', () {
      expect(Serving.fromJson(null), isNull);
      expect(Serving.fromJson(<String, dynamic>{}), isNull);
      expect(Serving.fromJson({'amount': 'x', 'description': 'cup'}), isNull);
      expect(Serving.fromJson({'amount': 1, 'description': ''}), isNull);
    });
  });

  group('food nutrition', () {
    test('reads core nutrients from their columns', () {
      final food = buildFood();

      expect(food.nutrientPer100(NutrientId.energyKcal), 120);
      expect(food.nutrientPer100(NutrientId.protein), 22.5);
      expect(food.nutrientPer100(NutrientId.fat), 2.62);
    });

    test('reads extended nutrients from the extended set', () {
      final food = buildFood(extended: {NutrientId.sodium: 45.0});

      expect(food.nutrientPer100(NutrientId.sodium), 45);
      expect(food.nutrientPer100(NutrientId.potassium), isNull);
    });

    test('allNutrients merges core and extended', () {
      final food = buildFood(extended: {NutrientId.sodium: 45.0});
      final all = food.allNutrients;

      expect(all[NutrientId.energyKcal], 120);
      expect(all[NutrientId.sodium], 45);
      expect(all.has(NutrientId.calcium), isFalse);
    });

    test('a core nutrient the source omitted stays unknown', () {
      final food = buildFood(kcal: null);

      expect(food.nutrientPer100(NutrientId.energyKcal), isNull);
      expect(food.allNutrients.has(NutrientId.energyKcal), isFalse);
    });

    test('scales nutrition by grams', () {
      final food = buildFood(extended: {NutrientId.sodium: 45.0});
      final for200g = food.nutrientsForGrams(200);

      expect(for200g[NutrientId.energyKcal], closeTo(240, 1e-9));
      expect(for200g[NutrientId.protein], closeTo(45, 1e-9));
      expect(for200g[NutrientId.sodium], closeTo(90, 1e-9));
    });

    test('scales from a convertible serving', () {
      final food = buildFood(
        servings: const [Serving(amount: 1, description: 'cup', grams: 200)],
      );

      final nutrients = food.nutrientsForServing(food.servings.first, 1);

      expect(nutrients, isNotNull);
      expect(nutrients![NutrientId.energyKcal], closeTo(240, 1e-9));
    });

    test('returns null for a serving with no known weight', () {
      final food = buildFood(
        servings: const [Serving(amount: 1, description: 'container')],
      );

      expect(
        food.nutrientsForServing(food.servings.first, 1),
        isNull,
        reason: 'the honest answer, not a guessed number',
      );
    });

    test('zero or negative grams yield nothing', () {
      final food = buildFood();
      expect(food.nutrientsForGrams(0).isEmpty, isTrue);
      expect(food.nutrientsForGrams(-5).isEmpty, isTrue);
    });
  });

  group('food identity and state', () {
    test('derives its stable id from source and reference', () {
      final food = buildFood();
      expect(food.id, 'usda:sr_legacy:171077');
    });

    test('normalises the barcode on construction', () {
      final food = buildFood(barcode: '0-49000-05010-3');
      expect(food.barcode, '00049000050103');
    });

    test('an unusable barcode becomes null rather than garbage', () {
      expect(buildFood(barcode: '123').barcode, isNull);
      expect(buildFood(barcode: 'abc').barcode, isNull);
      expect(buildFood().barcode, isNull);
    });

    test('processingLevel is nullable and defaults to unknown', () {
      // USDA publishes no processing classification, so catalogue foods
      // import as null rather than being assigned a guess.
      expect(buildFood().processingLevel, isNull);
      expect(
        buildFood(processingLevel: 'unprocessed').processingLevel,
        'unprocessed',
      );
    });

    test('a superseded food is resolvable but not searchable', () {
      final food = buildFood(supersededBy: 'usda:branded:999');

      expect(food.isSuperseded, isTrue);
      expect(food.isSearchable, isFalse);
    });

    test('an archived food is hidden from search but still a record', () {
      final food = buildFood(archived: true);

      expect(food.archived, isTrue);
      expect(food.isSearchable, isFalse);
      expect(food.name, isNotEmpty, reason: 'archival is not deletion');
    });

    test('takes its ranking prior from its source', () {
      expect(
        buildFood(
          source: FoodSource.usdaFoundation,
          sourceRef: '1',
        ).dataQuality,
        FoodSource.rankingPriorFor(FoodSource.usdaFoundation),
      );
      expect(
        buildFood(source: FoodSource.usdaBranded, sourceRef: '1').dataQuality,
        FoodSource.rankingPriorFor(FoodSource.usdaBranded),
      );
    });

    test('default serving is the flagged one, else the first', () {
      final flagged = buildFood(
        servings: const [
          Serving(amount: 1, description: 'oz', grams: 28.35),
          Serving(amount: 1, description: 'cup', grams: 240, isDefault: true),
        ],
      );
      expect(flagged.defaultServing!.description, 'cup');

      final unflagged = buildFood(
        servings: const [Serving(amount: 1, description: 'oz', grams: 28.35)],
      );
      expect(unflagged.defaultServing!.description, 'oz');

      expect(buildFood().defaultServing, isNull);
    });

    test('convertibleServings excludes unknown-weight servings', () {
      final food = buildFood(
        servings: const [
          Serving(amount: 1, description: 'cup', grams: 240),
          Serving(amount: 1, description: 'container'),
        ],
      );

      expect(food.convertibleServings.length, 1);
      expect(food.convertibleServings.single.description, 'cup');
    });

    test('servings are unmodifiable', () {
      final food = buildFood(
        servings: const [Serving(amount: 1, description: 'cup', grams: 240)],
      );
      expect(
        () => food.servings.add(const Serving(amount: 1, description: 'x')),
        throwsUnsupportedError,
      );
    });

    test('copyWith preserves identity', () {
      final original = buildFood();
      final edited = original.copyWith(name: 'Renamed');

      expect(edited.id, original.id);
      expect(edited.source, original.source);
      expect(edited.name, 'Renamed');
    });
  });
}
