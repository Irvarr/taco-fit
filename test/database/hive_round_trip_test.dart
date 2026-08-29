// test/database/hive_round_trip_test.dart
//
// Verifies the generated adapters actually serialize and deserialize every
// field, including the ones added in this phase. A field that silently fails to
// persist would look fine in memory and be gone after a restart.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/database/hive_setup.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/models/user_goals.dart';

import '../support/hive_test_harness.dart';

void main() {
  late HiveTestStore store;

  setUp(() async {
    store = await HiveTestStore.open();
  });

  tearDown(() async {
    await store.dispose();
  });

  group('MealEntry', () {
    test('every field survives a write, restart and read', () async {
      final original = MealEntry(
        id: 'round-trip-1',
        foodId: 'chicken_breast_raw',
        foodName: 'Chicken Breast (Raw)',
        grams: 187.5,
        calories: 309.375,
        protein: 58.125,
        carbs: 0,
        fats: 6.75,
        processingLevel: 'unprocessed',
        loggedAt: DateTime(2026, 8, 29, 12, 30, 45),
        category: MealCategory.dinner,
        diaryDateIso: '2026-08-29',
        updatedAt: DateTime(2026, 8, 30, 9, 15),
      );

      await HiveSetup.mealsBox.put(original.id, original);
      await store.restart();

      final loaded = HiveSetup.mealsBox.get('round-trip-1')!;
      expect(loaded.id, original.id);
      expect(loaded.foodId, original.foodId);
      expect(loaded.foodName, original.foodName);
      expect(loaded.grams, original.grams);
      expect(loaded.calories, original.calories);
      expect(loaded.protein, original.protein);
      expect(loaded.carbs, original.carbs);
      expect(loaded.fats, original.fats);
      expect(loaded.processingLevel, original.processingLevel);
      expect(loaded.loggedAt, original.loggedAt);
      expect(loaded.category, original.category);
      expect(loaded.diaryDateIso, original.diaryDateIso);
      expect(loaded.updatedAt, original.updatedAt);
      expect(loaded.diaryDate, const DiaryDate(2026, 8, 29));
    });

    test('null optional fields round-trip as null', () async {
      // This is the shape a pre-v1 record decodes into, so it must be readable.
      final original = MealEntry(
        id: 'nullable-1',
        foodId: 'oats',
        foodName: 'Oats',
        grams: 50,
        calories: 190,
        protein: 6.5,
        carbs: 33,
        fats: 3.4,
        processingLevel: 'minimally_processed',
        loggedAt: DateTime(2026, 8, 29, 7),
        category: null,
        diaryDateIso: null,
        updatedAt: null,
      );

      await HiveSetup.mealsBox.put(original.id, original);
      await store.restart();

      final loaded = HiveSetup.mealsBox.get('nullable-1')!;
      expect(loaded.category, isNull);
      expect(loaded.diaryDateIso, isNull);
      expect(loaded.updatedAt, isNull);
      // The fallback still yields a usable diary day.
      expect(loaded.diaryDate, const DiaryDate(2026, 8, 29));
      expect(loaded.calories, 190);
    });

    test('doubles keep full precision', () async {
      final original = MealEntry(
        id: 'precision-1',
        foodId: 'f',
        foodName: 'F',
        grams: 33.333333,
        calories: 54.99999,
        protein: 10.333333333,
        carbs: 1 / 3,
        fats: 0.1 + 0.2,
        processingLevel: 'processed',
        loggedAt: DateTime(2026, 8, 29, 7),
      );

      await HiveSetup.mealsBox.put(original.id, original);
      await store.restart();

      final loaded = HiveSetup.mealsBox.get('precision-1')!;
      expect(loaded.grams, original.grams);
      expect(loaded.calories, original.calories);
      expect(loaded.protein, original.protein);
      expect(loaded.carbs, original.carbs);
      expect(loaded.fats, original.fats);
    });

    test('the box holds many entries independently', () async {
      for (var i = 0; i < 25; i++) {
        await HiveSetup.mealsBox.put(
          'bulk-$i',
          MealEntry(
            id: 'bulk-$i',
            foodId: 'f$i',
            foodName: 'Food $i',
            grams: 100,
            calories: i.toDouble(),
            protein: 1,
            carbs: 1,
            fats: 1,
            processingLevel: 'unprocessed',
            loggedAt: DateTime(2026, 8, 29, 7),
            diaryDateIso: '2026-08-29',
          ),
        );
      }

      await store.restart();

      expect(HiveSetup.mealsBox.length, 25);
      expect(HiveSetup.mealsBox.get('bulk-7')!.calories, 7);
      expect(HiveSetup.mealsBox.get('bulk-24')!.calories, 24);
    });
  });

  group('UserGoals', () {
    test('every field survives a write, restart and read', () async {
      final original = UserGoals(
        calories: 2350,
        protein: 176,
        carbs: 235,
        fats: 78,
        goalMode: UserGoals.modePercent,
        proteinPct: 30,
        carbsPct: 40,
        fatsPct: 30,
      );

      await HiveSetup.goalsBox.put('goals', original);
      await store.restart();

      final loaded = HiveSetup.goalsBox.get('goals')!;
      expect(loaded.calories, original.calories);
      expect(loaded.protein, original.protein);
      expect(loaded.carbs, original.carbs);
      expect(loaded.fats, original.fats);
      expect(loaded.goalMode, original.goalMode);
      expect(loaded.proteinPct, original.proteinPct);
      expect(loaded.carbsPct, original.carbsPct);
      expect(loaded.fatsPct, original.fatsPct);
    });
  });

  group('app metadata box', () {
    test('primitive values round-trip', () async {
      await HiveSetup.appMetaBox.put('an_int', 7);
      await HiveSetup.appMetaBox.put('a_string', 'hello');

      await store.restart();

      expect(HiveSetup.appMetaBox.get('an_int'), 7);
      expect(HiveSetup.appMetaBox.get('a_string'), 'hello');
    });

    test('a missing key returns null', () {
      expect(HiveSetup.appMetaBox.get('never_written'), isNull);
    });
  });
}
