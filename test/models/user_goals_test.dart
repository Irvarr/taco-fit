// test/models/user_goals_test.dart
//
// UserGoals converts between gram targets and percentage targets in both
// directions. Every progress bar, "remaining" figure and goal comparison in
// the app depends on that conversion staying self-consistent.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/models/user_goals.dart';

void main() {
  group('defaults', () {
    test('default goals keep grams and percentages synchronized', () {
      final goals = UserGoals.defaults().synced();

      expect(goals.calories, 2000);
      expect(
        goals.proteinPct + goals.carbsPct + goals.fatsPct,
        closeTo(100, 0.01),
      );
      expect(goals.effectiveProtein, closeTo(150, 0.01));
      expect(goals.effectiveCarbs, closeTo(200, 0.01));
      expect(goals.effectiveFats, closeTo(66.67, 0.01));
    });
  });

  group('grams to percentages', () {
    test('derives percentages using 4/4/9 calories per gram', () {
      // 200g carbs = 800 kcal = 40% of 2000.
      final goals = UserGoals(
        calories: 2000,
        protein: 150,
        carbs: 200,
        fats: 2000 * 0.30 / 9,
      );

      expect(goals.displayProteinPct, closeTo(30, 0.01));
      expect(goals.displayCarbsPct, closeTo(40, 0.01));
      expect(goals.displayFatsPct, closeTo(30, 0.01));
    });

    test('synced() writes the derived percentages onto the record', () {
      final synced = UserGoals(
        calories: 1800,
        protein: 135,
        carbs: 180,
        fats: 60,
      ).synced();

      expect(synced.proteinPct, closeTo(synced.displayProteinPct, 0.001));
      expect(synced.carbsPct, closeTo(synced.displayCarbsPct, 0.001));
      expect(synced.fatsPct, closeTo(synced.displayFatsPct, 0.001));
      expect(synced.goalMode, UserGoals.modePercent);
    });

    test('percentages are zero rather than NaN when calories are zero', () {
      final goals = UserGoals(calories: 0, protein: 0, carbs: 0, fats: 0);

      expect(goals.displayProteinPct, 0);
      expect(goals.displayCarbsPct, 0);
      expect(goals.displayFatsPct, 0);
      expect(goals.percentTotal, 0);
    });
  });

  group('percentages to grams', () {
    test('normalized() converts percentages into gram targets', () {
      final normalized = UserGoals(
        calories: 2000,
        protein: 0,
        carbs: 0,
        fats: 0,
        goalMode: UserGoals.modePercent,
        proteinPct: 30,
        carbsPct: 40,
        fatsPct: 30,
      ).normalized();

      expect(normalized.effectiveProtein, closeTo(150, 0.01)); // 600/4
      expect(normalized.effectiveCarbs, closeTo(200, 0.01)); // 800/4
      expect(normalized.effectiveFats, closeTo(66.67, 0.01)); // 600/9
    });

    test('percentages that do not total 100 fall back to the gram values', () {
      final normalized = UserGoals(
        calories: 2000,
        protein: 111,
        carbs: 222,
        fats: 33,
        goalMode: UserGoals.modePercent,
        proteinPct: 10,
        carbsPct: 10,
        fatsPct: 10, // only 30%, so the percentages are not trustworthy
      ).normalized();

      expect(normalized.effectiveProtein, closeTo(111, 0.01));
      expect(normalized.effectiveCarbs, closeTo(222, 0.01));
      expect(normalized.effectiveFats, closeTo(33, 0.01));
    });
  });

  group('round trips', () {
    test('grams survive a synced/normalized round trip', () {
      final original = UserGoals(
        calories: 2400,
        protein: 180,
        carbs: 240,
        fats: 80,
      );
      final roundTripped = original.synced().normalized();

      expect(roundTripped.calories, original.calories);
      expect(roundTripped.effectiveProtein, closeTo(original.protein, 0.01));
      expect(roundTripped.effectiveCarbs, closeTo(original.carbs, 0.01));
      expect(roundTripped.effectiveFats, closeTo(original.fats, 0.01));
    });

    test('changing calories rescales grams while percentages hold', () {
      final original = UserGoals.defaults().synced();
      final doubled = original.copyWith(calories: 4000).normalized();

      expect(doubled.displayProteinPct, closeTo(original.proteinPct, 0.01));
      expect(doubled.displayCarbsPct, closeTo(original.carbsPct, 0.01));
      expect(doubled.displayFatsPct, closeTo(original.fatsPct, 0.01));
      expect(
        doubled.effectiveProtein,
        closeTo(original.effectiveProtein * 2, 0.01),
      );
    });

    test('copyWith leaves unspecified fields untouched', () {
      final original = UserGoals.defaults();
      final updated = original.copyWith(calories: 2500);

      expect(updated.calories, 2500);
      expect(updated.protein, original.protein);
      expect(updated.carbs, original.carbs);
      expect(updated.fats, original.fats);
      expect(updated.goalMode, original.goalMode);
    });
  });
}
