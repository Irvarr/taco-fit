// test/food/nutrients_test.dart
//
// Two things are protected here.
//
// Units: a nutrient amount without an unambiguous unit is a number that will
// eventually be displayed wrongly. The registry is the only place units live.
//
// Missing vs zero: branded label data carries roughly a dozen nutrients
// against 40-90 for lab foods. If absent silently becomes 0, every daily total
// for someone logging packaged food is understated while looking authoritative.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/food/nutrient_amounts.dart';
import 'package:macro_taco/food/nutrient_registry.dart';

void main() {
  group('registry integrity', () {
    test('holds the reviewed 18 launch nutrients', () {
      expect(NutrientRegistry.all.length, 18);
    });

    test('ids are unique', () {
      final ids = NutrientRegistry.all.map((n) => n.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('display order is unique so lists are deterministic', () {
      final orders = NutrientRegistry.all.map((n) => n.displayOrder).toList();
      expect(orders.toSet().length, orders.length);
    });

    test('every nutrient has a canonical unit from the allowed set', () {
      for (final nutrient in NutrientRegistry.all) {
        expect(
          NutrientUnit.all,
          contains(nutrient.unit),
          reason: '${nutrient.id} has unit "${nutrient.unit}"',
        );
      }
    });

    test('every nutrient maps to at least one FDC nutrient number', () {
      for (final nutrient in NutrientRegistry.all) {
        expect(nutrient.fdcNutrientIds, isNotEmpty, reason: nutrient.id);
      }
    });

    test('canonical units are exactly as reviewed', () {
      const expected = <String, String>{
        NutrientId.energyKcal: NutrientUnit.kcal,
        NutrientId.protein: NutrientUnit.grams,
        NutrientId.carbohydrate: NutrientUnit.grams,
        NutrientId.fat: NutrientUnit.grams,
        NutrientId.fiber: NutrientUnit.grams,
        NutrientId.sugar: NutrientUnit.grams,
        NutrientId.saturatedFat: NutrientUnit.grams,
        NutrientId.monounsaturatedFat: NutrientUnit.grams,
        NutrientId.polyunsaturatedFat: NutrientUnit.grams,
        NutrientId.transFat: NutrientUnit.grams,
        NutrientId.cholesterol: NutrientUnit.milligrams,
        NutrientId.sodium: NutrientUnit.milligrams,
        NutrientId.potassium: NutrientUnit.milligrams,
        NutrientId.calcium: NutrientUnit.milligrams,
        NutrientId.iron: NutrientUnit.milligrams,
        NutrientId.vitaminD: NutrientUnit.micrograms,
        NutrientId.vitaminARae: NutrientUnit.micrograms,
        NutrientId.vitaminC: NutrientUnit.milligrams,
      };
      for (final entry in expected.entries) {
        expect(
          NutrientRegistry.unitOf(entry.key),
          entry.value,
          reason: 'wrong unit for ${entry.key}',
        );
      }
    });

    test('micrograms display as µg', () {
      expect(NutrientRegistry.byId(NutrientId.vitaminD)!.unitSymbol, 'µg');
    });
  });

  group('core vs extended split', () {
    test('exactly four nutrients are core', () {
      expect(NutrientRegistry.core.map((n) => n.id), <String>[
        NutrientId.energyKcal,
        NutrientId.protein,
        NutrientId.carbohydrate,
        NutrientId.fat,
      ]);
    });

    test('fiber is extended, not core', () {
      // Moved out during the Phase 3 review: frequently absent on branded
      // label data and not shown per search result.
      final fiber = NutrientRegistry.byId(NutrientId.fiber)!;
      expect(fiber.isCore, isFalse);
      expect(NutrientRegistry.extended.map((n) => n.id), contains(fiber.id));
    });

    test('core plus extended accounts for every nutrient', () {
      expect(
        NutrientRegistry.core.length + NutrientRegistry.extended.length,
        NutrientRegistry.all.length,
      );
    });
  });

  group('unit conversion', () {
    test('vitamin A IU is never converted to RAE', () {
      // The factor depends on the precursor (retinol x0.3, beta-carotene
      // x0.05) and FDC does not reliably state it. Any single factor is wrong
      // for most foods, so the nutrient stays unknown instead.
      expect(NutrientConversion.vitaminAIuToRae(1000), isNull);
      expect(NutrientConversion.vitaminAIuToRae(0), isNull);
    });

    test('vitamin A maps only from RAE, never from the IU nutrient number', () {
      final vitaminA = NutrientRegistry.byId(NutrientId.vitaminARae)!;
      expect(vitaminA.fdcNutrientIds, contains(1106)); // RAE
      expect(vitaminA.fdcNutrientIds, isNot(contains(1104))); // IU
    });

    test('vitamin D IU converts exactly, at 40 IU per microgram', () {
      expect(NutrientConversion.vitaminDIuToMicrograms(40), closeTo(1.0, 1e-9));
      expect(NutrientConversion.vitaminDIuToMicrograms(400), closeTo(10, 1e-9));
      expect(NutrientConversion.vitaminDIuToMicrograms(0), 0);
    });

    test('ounces convert exactly to grams', () {
      expect(NutrientConversion.ouncesToGrams(1), closeTo(28.349523125, 1e-9));
    });
  });

  group('unknown is not zero', () {
    test('an absent nutrient reads as null, not 0', () {
      final amounts = NutrientAmounts.from(<String, double>{
        NutrientId.protein: 25.0,
      });

      expect(amounts[NutrientId.protein], 25.0);
      expect(amounts[NutrientId.potassium], isNull);
      expect(amounts.has(NutrientId.potassium), isFalse);
    });

    test('a known zero is distinguishable from unknown', () {
      final amounts = NutrientAmounts.from(<String, double>{
        NutrientId.sugar: 0.0,
      });

      expect(amounts[NutrientId.sugar], 0.0);
      expect(amounts.has(NutrientId.sugar), isTrue);
      expect(amounts.has(NutrientId.fiber), isFalse);
      expect(amounts[NutrientId.fiber], isNull);
    });

    test('removing a nutrient is different from setting it to zero', () {
      final base = NutrientAmounts.from(<String, double>{
        NutrientId.sodium: 100.0,
      });

      final zeroed = base.withAmount(NutrientId.sodium, 0);
      final removed = base.withoutAmount(NutrientId.sodium);

      expect(zeroed.has(NutrientId.sodium), isTrue);
      expect(zeroed[NutrientId.sodium], 0.0);
      expect(removed.has(NutrientId.sodium), isFalse);
      expect(zeroed, isNot(removed));
    });

    test('drops nutrients this build does not know', () {
      final amounts = NutrientAmounts.from(<String, double>{
        NutrientId.protein: 10,
        'invented_by_a_newer_build': 5,
      });

      expect(amounts.length, 1);
      expect(amounts.has(NutrientId.protein), isTrue);
    });

    test('drops non-finite values rather than storing NaN', () {
      final amounts = NutrientAmounts.from(<String, double>{
        NutrientId.protein: double.nan,
        NutrientId.fat: double.infinity,
        NutrientId.sodium: 5,
      });

      expect(amounts.length, 1);
      expect(amounts[NutrientId.sodium], 5);
    });
  });

  group('scaling', () {
    test('scales known values and leaves unknowns unknown', () {
      final per100 = NutrientAmounts.from(<String, double>{
        NutrientId.protein: 20.0,
        NutrientId.sodium: 400.0,
      });

      final for250g = per100.scaled(2.5);

      expect(for250g[NutrientId.protein], closeTo(50, 1e-9));
      expect(for250g[NutrientId.sodium], closeTo(1000, 1e-9));
      expect(for250g[NutrientId.potassium], isNull, reason: 'must not invent');
    });

    test('scaling by zero yields known zeros, not unknowns', () {
      final scaled = NutrientAmounts.from(<String, double>{
        NutrientId.protein: 20.0,
      }).scaled(0);

      expect(scaled.has(NutrientId.protein), isTrue);
      expect(scaled[NutrientId.protein], 0.0);
    });
  });

  group('coverage-aware aggregation', () {
    test('reports how many items had data', () {
      // Three foods, only two report potassium.
      final items = [
        NutrientAmounts.from({NutrientId.potassium: 500.0}),
        NutrientAmounts.from({NutrientId.potassium: 700.0}),
        NutrientAmounts.from({NutrientId.protein: 10.0}),
      ];

      final total = NutrientAggregator.total(items, NutrientId.potassium);

      expect(total.amount, closeTo(1200, 1e-9));
      expect(total.foodsWithData, 2);
      expect(total.totalFoods, 3);
      expect(total.isPartial, isTrue);
      expect(total.isComplete, isFalse);
      expect(total.coverage, closeTo(2 / 3, 1e-9));
    });

    test('full coverage is marked complete', () {
      final items = [
        NutrientAmounts.from({NutrientId.protein: 10.0}),
        NutrientAmounts.from({NutrientId.protein: 20.0}),
      ];

      final total = NutrientAggregator.total(items, NutrientId.protein);

      expect(total.amount, 30);
      expect(total.isComplete, isTrue);
      expect(total.isPartial, isFalse);
      expect(total.coverage, 1.0);
    });

    test('no data means hasData is false — never a displayed zero', () {
      final items = [
        NutrientAmounts.from({NutrientId.protein: 10.0}),
        NutrientAmounts.from({NutrientId.protein: 20.0}),
      ];

      final total = NutrientAggregator.total(items, NutrientId.calcium);

      expect(total.hasData, isFalse);
      expect(total.foodsWithData, 0);
      expect(total.totalFoods, 2);
    });

    test('known zeros count as data', () {
      final items = [
        NutrientAmounts.from({NutrientId.sugar: 0.0}),
        NutrientAmounts.from({NutrientId.sugar: 0.0}),
      ];

      final total = NutrientAggregator.total(items, NutrientId.sugar);

      expect(total.hasData, isTrue, reason: 'measured-as-none is still data');
      expect(total.isComplete, isTrue);
      expect(total.amount, 0);
    });

    test('an empty day has no data rather than zeros', () {
      final total = NutrientAggregator.total(
        const <NutrientAmounts>[],
        NutrientId.protein,
      );

      expect(total.hasData, isFalse);
      expect(total.totalFoods, 0);
      expect(total.coverage, 0);
    });

    test('totalAll covers every registry nutrient', () {
      final totals = NutrientAggregator.totalAll([
        NutrientAmounts.from({NutrientId.protein: 10.0}),
      ]);

      expect(totals.length, NutrientRegistry.all.length);
      expect(totals[NutrientId.protein]!.hasData, isTrue);
      expect(totals[NutrientId.calcium]!.hasData, isFalse);
    });

    test('totalReported returns only nutrients someone reported', () {
      final totals = NutrientAggregator.totalReported([
        NutrientAmounts.from({NutrientId.protein: 10.0}),
        NutrientAmounts.from({NutrientId.sodium: 5.0}),
      ]);

      expect(totals.keys,
          unorderedEquals([NutrientId.protein, NutrientId.sodium]));
      expect(totals[NutrientId.protein]!.foodsWithData, 1);
      expect(totals[NutrientId.protein]!.totalFoods, 2);
    });

    test('a total carries its canonical unit', () {
      final total = NutrientAggregator.total(
        [
          NutrientAmounts.from({NutrientId.sodium: 100.0})
        ],
        NutrientId.sodium,
      );
      expect(total.unit, NutrientUnit.milligrams);
    });
  });
}
