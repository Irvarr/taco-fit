// test/providers/meal_log_provider_test.dart
//
// The provider owns the "active day" concept and every write path into the food
// log. These tests cover the state transitions users hit constantly: logging,
// deleting, re-logging and moving between days.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/food/catalog_food.dart';
import 'package:macro_taco/food/nutrient_amounts.dart';
import 'package:macro_taco/food/portion.dart';
import 'package:macro_taco/food/serving.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/providers/meal_log_provider.dart';

import '../support/hive_test_harness.dart';

final chicken = CatalogFood.fromSource(
  source: 'usda_foundation',
  sourceRef: '1',
  name: 'Chicken Breast',
  kcalPer100: 165,
  proteinPer100: 31,
  carbPer100: 0,
  fatPer100: 3.6,
  extendedNutrients: NutrientAmounts.from({'sodium': 50, 'fiber': 0}),
  servings: const [
    Serving(amount: 3, description: 'slices', grams: 84, isDefault: true),
  ],
);

void main() {
  late HiveTestStore store;
  late MealLogProvider provider;
  var idCounter = 0;

  setUp(() async {
    store = await HiveTestStore.open();
    idCounter = 0;
    provider = MealLogProvider(idGenerator: () => 'id-${idCounter++}');
  });

  tearDown(() async {
    provider.dispose();
    await store.dispose();
  });

  group('initial state', () {
    test('starts on today with an empty log', () {
      expect(provider.activeDay, DiaryDate.today());
      expect(provider.isViewingToday, isTrue);
      expect(provider.isEmpty, isTrue);
      expect(provider.day.totalCalories, 0);
    });
  });

  group('logging', () {
    test('scales macros by grams and updates totals', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(200),
        category: MealCategory.lunch,
      );

      expect(provider.meals.length, 1);
      final entry = provider.meals.single;
      expect(entry.calories, closeTo(330, 0.001));
      expect(entry.protein, closeTo(62, 0.001));
      expect(entry.fats, closeTo(7.2, 0.001));
      expect(provider.day.totalCalories, closeTo(330, 0.001));
      expect(provider.day.totalProtein, closeTo(62, 0.001));
    });

    test('assigns the entry to today by default', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.breakfast,
      );

      expect(provider.meals.single.diaryDate, DiaryDate.today());
      expect(provider.meals.single.diaryDateIso, DiaryDate.today().iso);
    });

    test('gives each entry a distinct stable ID', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.breakfast,
      );
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );

      final ids = provider.meals.map((e) => e.id).toSet();
      expect(ids.length, 2);
    });

    test('can log to an explicit past day without changing the view', () async {
      final yesterday = DiaryDate.today().previousDay;

      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.dinner,
        diaryDate: yesterday,
      );

      // The entry landed on yesterday, so today's view stays empty.
      expect(provider.isEmpty, isTrue);
      expect(provider.activeDay, DiaryDate.today());

      provider.setActiveDay(yesterday);
      expect(provider.meals.length, 1);
      expect(provider.meals.single.diaryDate, yesterday);
    });

    test('aggregation reflects the logged meal category', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.dinner,
      );

      final agg = provider.day;
      expect(agg.groupFor(MealCategory.dinner).calories, closeTo(165, 0.001));
      expect(agg.groupFor(MealCategory.breakfast).isEmpty, isTrue);
    });

    test('notifies listeners', () async {
      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );

      expect(notifications, greaterThan(0));
    });
  });

  group('day navigation', () {
    test('switching days isolates the entries shown', () async {
      final today = DiaryDate.today();
      final yesterday = today.previousDay;

      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );
      await provider.logFood(
        chicken,
        const Portion.grams(300),
        category: MealCategory.dinner,
        diaryDate: yesterday,
      );

      expect(provider.meals.length, 1);
      expect(provider.day.totalCalories, closeTo(165, 0.001));

      provider.setActiveDay(yesterday);
      expect(provider.meals.length, 1);
      expect(provider.day.totalCalories, closeTo(495, 0.001));

      provider.setActiveDay(today);
      expect(provider.day.totalCalories, closeTo(165, 0.001));
    });

    test('goToToday returns to the current day', () {
      provider.setActiveDay(DiaryDate.today().addDays(-5));
      expect(provider.isViewingToday, isFalse);

      provider.goToToday();

      expect(provider.activeDay, DiaryDate.today());
      expect(provider.isViewingToday, isTrue);
    });

    test('a day with no entries shows zero totals', () {
      provider.setActiveDay(const DiaryDate(2020, 1, 1));

      expect(provider.isEmpty, isTrue);
      expect(provider.day.totalCalories, 0);
      expect(provider.day.totalCalories, 0);
    });

    test('setting the day already in view does not notify', () {
      var notifications = 0;
      provider.addListener(() => notifications++);

      provider.setActiveDay(provider.activeDay);

      expect(notifications, 0);
    });
  });

  group('delete', () {
    test('removes the entry and updates totals', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.dinner,
      );
      final target = provider.meals.first.id;

      await provider.deleteMeal(target);

      expect(provider.meals.length, 1);
      expect(provider.meals.any((e) => e.id == target), isFalse);
      expect(provider.day.totalCalories, closeTo(165, 0.001));
    });

    test('deleting the last entry empties the day', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );

      await provider.deleteMeal(provider.meals.single.id);

      expect(provider.isEmpty, isTrue);
      expect(provider.day.totalCalories, 0);
    });
  });

  group('update', () {
    test('changing grams updates the stored entry and totals', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );
      final original = provider.meals.single;

      await provider.updateMeal(
        original.copyWith(grams: 200, calories: 330, protein: 62),
      );

      final updated = provider.meals.single;
      expect(updated.id, original.id, reason: 'record ID must be stable');
      expect(updated.grams, 200);
      expect(provider.day.totalCalories, closeTo(330, 0.001));
      expect(provider.meals.length, 1, reason: 'must not duplicate');
    });

    test('stamps an edit timestamp', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );
      expect(provider.meals.single.updatedAt, isNull);

      await provider.updateMeal(provider.meals.single.copyWith(grams: 150));

      expect(provider.meals.single.updatedAt, isNotNull);
    });

    test('moving an entry to another meal keeps it on the same day', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );

      await provider.updateMeal(
        provider.meals.single.copyWith(category: MealCategory.dinner),
      );

      final agg = provider.day;
      expect(agg.groupFor(MealCategory.lunch).isEmpty, isTrue);
      expect(agg.groupFor(MealCategory.dinner).entries.length, 1);
    });
  });

  group('re-log', () {
    test('copies a past entry onto today as a new record', () async {
      final yesterday = DiaryDate.today().previousDay;
      await provider.logFood(
        chicken,
        const Portion.grams(150),
        category: MealCategory.dinner,
        diaryDate: yesterday,
      );
      provider.setActiveDay(yesterday);
      final original = provider.meals.single;

      await provider.copyEntries([original], to: DiaryDate.today());
      expect(provider.activeDay, yesterday, reason: 'the view stays put');
      provider.goToToday();
      expect(provider.meals.length, 1);

      final copy = provider.meals.single;
      expect(copy.id, isNot(original.id), reason: 'must be a new record');
      expect(copy.diaryDate, DiaryDate.today());
      expect(copy.grams, original.grams);
      expect(copy.calories, original.calories);
      expect(copy.category, original.category);

      // The original is untouched on its own day.
      provider.setActiveDay(yesterday);
      expect(provider.meals.single.id, original.id);
    });
  });

  group('what an entry remembers', () {
    test('extended nutrients are stored for the amount eaten', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(200),
        category: MealCategory.lunch,
      );
      final entry = provider.meals.single;
      expect(entry.nutrients!['sodium'], 100);
      expect(entry.nutrients!['fiber'], 0, reason: 'measured as none');
      expect(entry.nutrients!.containsKey('iron'), isFalse);
    });

    test('a household serving keeps its unit and its weight', () async {
      final units = PortionUnit.forFood(chicken);
      await provider.logFood(
        chicken,
        Portion(2, units.first),
        category: MealCategory.lunch,
      );
      final entry = provider.meals.single;
      expect(entry.amountLabel, '2 slices');
      expect(entry.grams, closeTo(56, 1e-9));
      expect(entry.calories, closeTo(92.4, 1e-9));
    });

    test('new fields survive a restart', () async {
      await provider.logFood(
        chicken,
        Portion.defaultFor(chicken),
        category: MealCategory.lunch,
      );
      await store.restart();
      final revived = MealLogProvider();
      addTearDown(revived.dispose);
      expect(revived.meals.single.amountLabel, '3 slices');
      expect(revived.meals.single.nutrients!['sodium'], closeTo(42, 1e-9));
    });
  });

  group('logging to the day in view', () {
    test('food added while viewing yesterday lands on yesterday', () async {
      final yesterday = DiaryDate.today().previousDay;
      provider.setActiveDay(yesterday);
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );
      expect(provider.meals.single.diaryDate, yesterday);
    });
  });

  group('undo', () {
    test('restores a deleted entry exactly', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );
      final entry = provider.meals.single;
      await provider.deleteMeal(entry.id);
      await provider.restoreMeal(entry);
      expect(provider.meals.single.id, entry.id);
      expect(provider.meals.single.updatedAt, isNull);
    });
  });

  group('recents', () {
    test('one row per food, latest amount first', () async {
      for (final grams in [100.0, 180.0]) {
        await provider.logFood(
          chicken,
          Portion.grams(grams),
          category: MealCategory.lunch,
        );
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await provider.quickAdd(
        name: '',
        calories: 300,
        category: MealCategory.snack,
      );
      expect(provider.recents.length, 2);
      expect(provider.recents.first.foodName, 'Quick add');
      expect(provider.recents.last.grams, 180);
    });
  });

  group('midnight', () {
    test('coming back the next day moves today forward', () {
      var now = DateTime(2026, 3, 1, 23, 50);
      final p = MealLogProvider(now: () => now);
      addTearDown(p.dispose);
      now = DateTime(2026, 3, 2, 7);
      p.handleResume();
      expect(p.activeDay, const DiaryDate(2026, 3, 2));
    });

    test('but leaves someone looking at an older day where they were', () {
      var now = DateTime(2026, 3, 1, 23, 50);
      final p = MealLogProvider(now: () => now);
      addTearDown(p.dispose);
      p.setActiveDay(const DiaryDate(2026, 2, 20));
      now = DateTime(2026, 3, 2, 7);
      p.handleResume();
      expect(p.activeDay, const DiaryDate(2026, 2, 20));
    });
  });

  group('history', () {
    test('groups every entry by diary date', () async {
      final today = DiaryDate.today();
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
      );
      await provider.logFood(
        chicken,
        const Portion.grams(100),
        category: MealCategory.lunch,
        diaryDate: today.previousDay,
      );

      final history = provider.history;

      expect(history.keys, contains(today));
      expect(history.keys, contains(today.previousDay));
      expect(history[today]!.length, 1);
    });

    test('days are ordered by date, not by when they were filled in', () async {
      final today = DiaryDate.today();
      for (final ago in [0, 9, 3]) {
        await provider.logFood(
          chicken,
          const Portion.grams(100),
          category: MealCategory.lunch,
          diaryDate: today.addDays(-ago),
        );
      }
      expect(provider.history.keys, [
        today,
        today.addDays(-3),
        today.addDays(-9),
      ]);
    });

    test('an empty log has empty history', () {
      expect(provider.history, isEmpty);
    });
  });

  group('persistence', () {
    test('logged entries survive a restart', () async {
      await provider.logFood(
        chicken,
        const Portion.grams(250),
        category: MealCategory.breakfast,
      );

      await store.restart();
      final revived = MealLogProvider();
      addTearDown(revived.dispose);

      expect(revived.meals.length, 1);
      expect(revived.meals.single.grams, 250);
      expect(revived.day.totalCalories, closeTo(412.5, 0.001));
    });
  });
}
