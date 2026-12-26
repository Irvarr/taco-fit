// test/services/backup_service_test.dart
//
// A backup is the only copy of someone's diary once their phone is gone, so
// it has to come back complete, and a bad file must never do harm.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/database/hive_setup.dart';
import 'package:macro_taco/food/catalog_food.dart';
import 'package:macro_taco/food/food_id.dart';
import 'package:macro_taco/food/food_repository.dart';
import 'package:macro_taco/food/nutrient_amounts.dart';
import 'package:macro_taco/food/portion.dart';
import 'package:macro_taco/food/serving.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/models/user_goals.dart';
import 'package:macro_taco/providers/food_library.dart';
import 'package:macro_taco/providers/goals_provider.dart';
import 'package:macro_taco/providers/meal_log_provider.dart';
import 'package:macro_taco/services/backup_service.dart';

import '../support/hive_test_harness.dart';

void main() {
  const service = BackupService();
  late HiveTestStore store;

  setUp(() async => store = await HiveTestStore.open());
  tearDown(() async => store.dispose());

  final id = FoodId.forCustom();
  final custom = CatalogFood(
    id: id,
    source: 'custom',
    sourceRef: FoodId.sourceRefOf(id)!,
    name: 'Abuela’s chili',
    kcalPer100: 120,
    proteinPer100: 9,
    carbPer100: 10,
    fatPer100: 5,
    extendedNutrients: NutrientAmounts.from({'fiber': 4}),
    servings: const [
      Serving(amount: 1, description: 'bowl', grams: 350, isDefault: true),
    ],
  );

  Future<String> fill() async {
    final library = FoodLibrary(catalog: const UnavailableFoodRepository());
    final log = MealLogProvider();
    await library.saveCustomFood(custom);
    await library.toggleFavorite(custom);
    await log.logFood(
      custom,
      Portion.defaultFor(custom),
      category: MealCategory.dinner,
      diaryDate: const DiaryDate(2026, 2, 28),
    );
    await log.quickAdd(
      name: 'Snack',
      calories: 210,
      category: MealCategory.snack,
    );
    await GoalsProvider().saveGoals(
      UserGoals(calories: 2300, protein: 160, carbs: 230, fats: 80),
    );
    return service.export();
  }

  test('a new phone gets everything back', () async {
    final file = await fill();
    await store.dispose();
    store = await HiveTestStore.open();

    final added = await service.restore(service.parse(file));

    expect(added, 2);
    final log = MealLogProvider()..setActiveDay(const DiaryDate(2026, 2, 28));
    final meal = log.meals.single;
    expect(meal.foodName, 'Abuela’s chili');
    expect(meal.amountLabel, '1 bowl');
    expect(meal.calories, closeTo(420, 1e-9));
    expect(meal.nutrients!['fiber'], closeTo(14, 1e-9));
    final library = FoodLibrary(catalog: const UnavailableFoodRepository());
    expect(library.customFoods.single.defaultServing!.grams, 350);
    expect((await library.favorites()).single.id, id);
    expect(GoalsProvider().targetCalories, 2300);
    expect(GoalsProvider().targetProtein, 160);
  });

  test('restoring twice adds nothing twice', () async {
    final file = await fill();
    expect(await service.restore(service.parse(file)), 0);
    expect(HiveSetup.mealsBox.length, 2);
    expect(HiveSetup.customFoodsBox.length, 1);
  });

  test('an old backup neither removes nor reverts newer work', () async {
    final file = await fill();
    final log = MealLogProvider()..setActiveDay(const DiaryDate(2026, 2, 28));
    await log.updateMeal(log.meals.single.copyWith(calories: 999));
    await log.quickAdd(name: 'New', calories: 1, category: MealCategory.lunch);

    await service.restore(service.parse(file));

    expect(HiveSetup.mealsBox.length, 3);
    log.reload();
    expect(
      log.meals.firstWhere((m) => m.foodName != 'New').calories,
      999,
      reason: 'the later edit wins',
    );
  });

  group('unusable files are refused before anything is written', () {
    late Map<String, dynamic> good;
    setUp(() async {
      good = jsonDecode(await fill()) as Map<String, dynamic>;
    });

    void refused(String contents, String reason) => expect(
      () => service.parse(contents),
      throwsA(isA<BackupException>()),
      reason: reason,
    );

    test('not a backup', () {
      refused('hello', 'not JSON');
      refused('[]', 'JSON of the wrong shape');
      refused('{"format":"something-else"}', 'another app');
      refused(jsonEncode({...good, 'version': 99}), 'made by a newer app');
    });

    test('damaged records', () {
      Map<String, dynamic> withMeal(Map<String, Object?> change) => {
        ...good,
        'meals': [
          {...(good['meals'] as List).first as Map<String, dynamic>, ...change},
        ],
      };
      refused(jsonEncode(withMeal({'calories': 'lots'})), 'text for a number');
      refused(jsonEncode(withMeal({'calories': -5})), 'negative');
      refused(jsonEncode(withMeal({'date': '2026-02-31'})), 'no such day');
      refused(jsonEncode(withMeal({'id': null})), 'no id');
    });

    test('cut off part way', () {
      final text = jsonEncode(good);
      refused(text.substring(0, text.length ~/ 2), 'truncated');
    });
  });
}
