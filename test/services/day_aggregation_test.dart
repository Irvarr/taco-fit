// test/services/day_aggregation_test.dart
//
// DayAggregation feeds every calorie and macro number the user sees on the
// Today, Nutrition and History screens. It is the single source of truth for
// totals, so these tests pin the arithmetic and the meal grouping.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/services/day_aggregation.dart';

MealEntry entry({
  String id = 'id',
  String? category,
  double calories = 0,
  double protein = 0,
  double carbs = 0,
  double fats = 0,
  DateTime? loggedAt,
}) {
  return MealEntry(
    id: id,
    foodId: 'food_$id',
    foodName: 'Food $id',
    grams: 100,
    calories: calories,
    protein: protein,
    carbs: carbs,
    fats: fats,
    processingLevel: 'unprocessed',
    loggedAt: loggedAt ?? DateTime(2026, 8, 29, 8),
    category: category,
  );
}

void main() {
  group('empty day', () {
    test('all totals are zero', () {
      final agg = DayAggregation.from([]);

      expect(agg.isEmpty, isTrue);
      expect(agg.totalCalories, 0);
      expect(agg.totalProtein, 0);
      expect(agg.totalCarbs, 0);
      expect(agg.totalFats, 0);
    });

    test('still exposes all four meal groups, each empty', () {
      final agg = DayAggregation.from([]);

      expect(agg.mealGroups.length, 4);
      expect(agg.mealGroups.every((g) => g.isEmpty), isTrue);
      expect(
        agg.mealGroups.map((g) => g.category),
        MealCategory.all,
        reason: 'groups must stay in display order even when empty',
      );
    });

    test('macro percentages are zero rather than NaN', () {
      final agg = DayAggregation.from([]);

      expect(agg.actualProteinPct, 0);
      expect(agg.actualCarbsPct, 0);
      expect(agg.actualFatsPct, 0);
    });
  });

  group('daily totals', () {
    test('sums every macro across all entries', () {
      final agg = DayAggregation.from([
        entry(
          id: 'a',
          category: MealCategory.breakfast,
          calories: 300,
          protein: 30,
          carbs: 20,
          fats: 10,
        ),
        entry(
          id: 'b',
          category: MealCategory.lunch,
          calories: 500.5,
          protein: 40,
          carbs: 45.5,
          fats: 15,
        ),
        entry(
          id: 'c',
          category: MealCategory.dinner,
          calories: 200,
          protein: 10,
          carbs: 5,
          fats: 5,
        ),
      ]);

      expect(agg.totalCalories, closeTo(1000.5, 0.001));
      expect(agg.totalProtein, closeTo(80, 0.001));
      expect(agg.totalCarbs, closeTo(70.5, 0.001));
      expect(agg.totalFats, closeTo(30, 0.001));
      expect(agg.isEmpty, isFalse);
    });

    test('day total equals the sum of the meal group totals', () {
      final agg = DayAggregation.from([
        entry(id: 'a', category: MealCategory.breakfast, calories: 300),
        entry(id: 'b', category: MealCategory.lunch, calories: 450),
        entry(id: 'c', category: MealCategory.snack, calories: 125),
        entry(id: 'd', category: MealCategory.snack, calories: 75),
      ]);

      final groupSum = agg.mealGroups.fold<double>(
        0,
        (sum, group) => sum + group.calories,
      );

      expect(groupSum, closeTo(agg.totalCalories, 0.001));
      expect(agg.totalCalories, closeTo(950, 0.001));
    });
  });

  group('meal grouping', () {
    test('routes each entry to its own category', () {
      final agg = DayAggregation.from([
        entry(
          id: 'a',
          category: MealCategory.breakfast,
          calories: 300,
          protein: 25,
        ),
        entry(id: 'b', category: MealCategory.dinner, calories: 700, fats: 20),
      ]);

      final breakfast = agg.groupFor(MealCategory.breakfast);
      final lunch = agg.groupFor(MealCategory.lunch);
      final dinner = agg.groupFor(MealCategory.dinner);

      expect(breakfast.calories, 300);
      expect(breakfast.protein, 25);
      expect(breakfast.entries.length, 1);

      expect(lunch.isEmpty, isTrue);
      expect(lunch.calories, 0);

      expect(dinner.calories, 700);
      expect(dinner.fats, 20);
    });

    test('sums multiple entries inside one meal', () {
      final agg = DayAggregation.from([
        entry(
          id: 'a',
          category: MealCategory.lunch,
          calories: 300,
          protein: 20,
        ),
        entry(
          id: 'b',
          category: MealCategory.lunch,
          calories: 250,
          protein: 15,
        ),
      ]);

      final lunch = agg.groupFor(MealCategory.lunch);
      expect(lunch.entries.length, 2);
      expect(lunch.calories, 550);
      expect(lunch.protein, 35);
    });

    test('an entry with no category counts as a snack', () {
      // Older entries were written before categories existed.
      final agg = DayAggregation.from([
        entry(id: 'legacy', category: null, calories: 210),
      ]);

      expect(agg.groupFor(MealCategory.snack).calories, 210);
      expect(agg.totalCalories, 210);
    });

    test('groups are returned in display order', () {
      final agg = DayAggregation.from([
        entry(id: 'a', category: MealCategory.dinner, calories: 100),
      ]);

      expect(agg.mealGroups.map((g) => g.category).toList(), [
        MealCategory.breakfast,
        MealCategory.lunch,
        MealCategory.dinner,
        MealCategory.snack,
      ]);
    });
  });

  group('macro percentage split', () {
    test('splits by calorie contribution using 4/4/9', () {
      // 50g protein (200 kcal) + 50g carbs (200 kcal) + 100/9 g fat (100 kcal)
      // = 500 macro kcal, so 40% / 40% / 20%.
      final agg = DayAggregation.from([
        entry(
          id: 'a',
          category: MealCategory.lunch,
          protein: 50,
          carbs: 50,
          fats: 100 / 9,
        ),
      ]);

      expect(agg.actualProteinPct, closeTo(40, 0.001));
      expect(agg.actualCarbsPct, closeTo(40, 0.001));
      expect(agg.actualFatsPct, closeTo(20, 0.001));
    });

    test('percentages total 100 when any macro is present', () {
      final agg = DayAggregation.from([
        entry(
          id: 'a',
          category: MealCategory.dinner,
          protein: 33,
          carbs: 71,
          fats: 22,
        ),
      ]);

      final total =
          agg.actualProteinPct + agg.actualCarbsPct + agg.actualFatsPct;
      expect(total, closeTo(100, 0.001));
    });
  });
}
