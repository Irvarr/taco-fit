import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/services/logging_stats.dart';

const DiaryDate today = DiaryDate(2026, 3, 10);

Map<DiaryDate, List<MealEntry>> history(Map<int, double> caloriesByDaysAgo) => {
  for (final MapEntry(key: ago, value: calories) in caloriesByDaysAgo.entries)
    today.addDays(-ago): [
      MealEntry(
        id: '$ago',
        foodId: MealEntry.quickAddFoodId,
        foodName: 'x',
        grams: 0,
        calories: calories,
        protein: 0,
        carbs: 0,
        fats: 0,
        processingLevel: MealEntry.processingUnknown,
        loggedAt: DateTime(2026, 3, 10),
      ),
    ],
};

void main() {
  test('an unfinished today does not break a streak', () {
    final stats = LoggingStats.from(history({1: 900, 2: 900, 4: 900}), today);
    expect(stats.streak, 2);
    expect(stats.daysLogged, 3);
  });

  test('the streak counts logging, whatever the calories', () {
    expect(LoggingStats.from(history({0: 5000, 1: 1}), today).streak, 2);
  });

  test('days without entries are unknown, not zero, and today waits', () {
    final stats = LoggingStats.from(history({0: 200, 1: 2000, 3: 1000}), today);
    expect(stats.averageCalories, 1500);
  });

  test('nothing logged', () {
    final stats = LoggingStats.from(const {}, today);
    expect(stats.streak, 0);
    expect(stats.averageCalories, isNull);
  });
}
