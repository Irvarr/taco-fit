// test/providers/meal_log_provider_test.dart
//
// The provider owns the "active day" concept and every write path into the food
// log. These tests cover the state transitions users hit constantly: logging,
// deleting, re-logging and moving between days.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/models/food.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/providers/meal_log_provider.dart';

import '../support/hive_test_harness.dart';

const chicken = Food(
  id: 'chicken_breast_raw',
  name: 'Chicken Breast (Raw)',
  caloriesPer100g: 165,
  proteinPer100g: 31,
  carbsPer100g: 0,
  fatsPer100g: 3.6,
  processingLevel: 'unprocessed',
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
      expect(provider.totals.calories, 0);
    });
  });

  group('logging', () {
    test('scales macros by grams and updates totals', () async {
      await provider.logMeal(chicken, 200, category: MealCategory.lunch);

      expect(provider.todaysMeals.length, 1);
      final entry = provider.todaysMeals.single;
      expect(entry.calories, closeTo(330, 0.001));
      expect(entry.protein, closeTo(62, 0.001));
      expect(entry.fats, closeTo(7.2, 0.001));
      expect(provider.totals.calories, closeTo(330, 0.001));
      expect(provider.totals.protein, closeTo(62, 0.001));
    });

    test('assigns the entry to today by default', () async {
      await provider.logMeal(chicken, 100, category: MealCategory.breakfast);

      expect(provider.todaysMeals.single.diaryDate, DiaryDate.today());
      expect(provider.todaysMeals.single.diaryDateIso, DiaryDate.today().iso);
    });

    test('gives each entry a distinct stable ID', () async {
      await provider.logMeal(chicken, 100, category: MealCategory.breakfast);
      await provider.logMeal(chicken, 100, category: MealCategory.lunch);

      final ids = provider.todaysMeals.map((e) => e.id).toSet();
      expect(ids.length, 2);
    });

    test('can log to an explicit past day without changing the view', () async {
      final yesterday = DiaryDate.today().previousDay;

      await provider.logMeal(
        chicken,
        100,
        category: MealCategory.dinner,
        diaryDate: yesterday,
      );

      // The entry landed on yesterday, so today's view stays empty.
      expect(provider.isEmpty, isTrue);
      expect(provider.activeDay, DiaryDate.today());

      provider.setActiveDay(yesterday);
      expect(provider.todaysMeals.length, 1);
      expect(provider.todaysMeals.single.diaryDate, yesterday);
    });

    test('aggregation reflects the logged meal category', () async {
      await provider.logMeal(chicken, 100, category: MealCategory.dinner);

      final agg = provider.dayAggregation;
      expect(agg.groupFor(MealCategory.dinner).calories, closeTo(165, 0.001));
      expect(agg.groupFor(MealCategory.breakfast).isEmpty, isTrue);
    });

    test('notifies listeners', () async {
      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.logMeal(chicken, 100, category: MealCategory.lunch);

      expect(notifications, greaterThan(0));
    });
  });

  group('day navigation', () {
    test('switching days isolates the entries shown', () async {
      final today = DiaryDate.today();
      final yesterday = today.previousDay;

      await provider.logMeal(chicken, 100, category: MealCategory.lunch);
      await provider.logMeal(
        chicken,
        300,
        category: MealCategory.dinner,
        diaryDate: yesterday,
      );

      expect(provider.todaysMeals.length, 1);
      expect(provider.totals.calories, closeTo(165, 0.001));

      provider.setActiveDay(yesterday);
      expect(provider.todaysMeals.length, 1);
      expect(provider.totals.calories, closeTo(495, 0.001));

      provider.setActiveDay(today);
      expect(provider.totals.calories, closeTo(165, 0.001));
    });

    test('resetToToday returns to the current day', () {
      provider.setActiveDay(DiaryDate.today().addDays(-5));
      expect(provider.isViewingToday, isFalse);

      provider.resetToToday();

      expect(provider.activeDay, DiaryDate.today());
      expect(provider.isViewingToday, isTrue);
    });

    test('a day with no entries shows zero totals', () {
      provider.setActiveDay(const DiaryDate(2020, 1, 1));

      expect(provider.isEmpty, isTrue);
      expect(provider.totals.calories, 0);
      expect(provider.dayAggregation.totalCalories, 0);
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
      await provider.logMeal(chicken, 100, category: MealCategory.lunch);
      await provider.logMeal(chicken, 100, category: MealCategory.dinner);
      final target = provider.todaysMeals.first.id;

      await provider.deleteMeal(target);

      expect(provider.todaysMeals.length, 1);
      expect(provider.todaysMeals.any((e) => e.id == target), isFalse);
      expect(provider.totals.calories, closeTo(165, 0.001));
    });

    test('deleting the last entry empties the day', () async {
      await provider.logMeal(chicken, 100, category: MealCategory.lunch);

      await provider.deleteMeal(provider.todaysMeals.single.id);

      expect(provider.isEmpty, isTrue);
      expect(provider.totals.calories, 0);
    });
  });

  group('update', () {
    test('changing grams updates the stored entry and totals', () async {
      await provider.logMeal(chicken, 100, category: MealCategory.lunch);
      final original = provider.todaysMeals.single;

      await provider.updateMeal(
        original.copyWith(grams: 200, calories: 330, protein: 62),
      );

      final updated = provider.todaysMeals.single;
      expect(updated.id, original.id, reason: 'record ID must be stable');
      expect(updated.grams, 200);
      expect(provider.totals.calories, closeTo(330, 0.001));
      expect(provider.todaysMeals.length, 1, reason: 'must not duplicate');
    });

    test('stamps an edit timestamp', () async {
      await provider.logMeal(chicken, 100, category: MealCategory.lunch);
      expect(provider.todaysMeals.single.updatedAt, isNull);

      await provider.updateMeal(
        provider.todaysMeals.single.copyWith(grams: 150),
      );

      expect(provider.todaysMeals.single.updatedAt, isNotNull);
    });

    test('moving an entry to another meal keeps it on the same day', () async {
      await provider.logMeal(chicken, 100, category: MealCategory.lunch);

      await provider.updateMeal(
        provider.todaysMeals.single.copyWith(category: MealCategory.dinner),
      );

      final agg = provider.dayAggregation;
      expect(agg.groupFor(MealCategory.lunch).isEmpty, isTrue);
      expect(agg.groupFor(MealCategory.dinner).entries.length, 1);
    });
  });

  group('re-log', () {
    test('copies a past entry onto today as a new record', () async {
      final yesterday = DiaryDate.today().previousDay;
      await provider.logMeal(
        chicken,
        150,
        category: MealCategory.dinner,
        diaryDate: yesterday,
      );
      provider.setActiveDay(yesterday);
      final original = provider.todaysMeals.single;

      await provider.reLogMeal(original);

      // Snaps back to today so the user sees the new entry.
      expect(provider.activeDay, DiaryDate.today());
      expect(provider.todaysMeals.length, 1);

      final copy = provider.todaysMeals.single;
      expect(copy.id, isNot(original.id), reason: 'must be a new record');
      expect(copy.diaryDate, DiaryDate.today());
      expect(copy.grams, original.grams);
      expect(copy.calories, original.calories);
      expect(copy.category, original.category);

      // The original is untouched on its own day.
      provider.setActiveDay(yesterday);
      expect(provider.todaysMeals.single.id, original.id);
    });
  });

  group('history', () {
    test('groups every entry by diary date', () async {
      final today = DiaryDate.today();
      await provider.logMeal(chicken, 100, category: MealCategory.lunch);
      await provider.logMeal(
        chicken,
        100,
        category: MealCategory.lunch,
        diaryDate: today.previousDay,
      );

      final history = provider.getHistory();

      expect(history.keys, contains(today));
      expect(history.keys, contains(today.previousDay));
      expect(history[today]!.length, 1);
    });

    test('an empty log has empty history', () {
      expect(provider.getHistory(), isEmpty);
    });
  });

  group('persistence', () {
    test('logged entries survive a restart', () async {
      await provider.logMeal(chicken, 250, category: MealCategory.breakfast);

      await store.restart();
      final revived = MealLogProvider();
      addTearDown(revived.dispose);

      expect(revived.todaysMeals.length, 1);
      expect(revived.todaysMeals.single.grams, 250);
      expect(revived.totals.calories, closeTo(412.5, 0.001));
    });
  });
}
