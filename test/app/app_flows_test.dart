// test/app/app_flows_test.dart
//
// What a person does with the app, end to end through its widgets. Several of
// these pin down bugs that shipped before; they are marked.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/database/box_recovery.dart';
import 'package:macro_taco/food/portion.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/widgets/meal_group_card.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/catalog_fixture.dart';

Future<void> logBroccoli(AppHarness app, {int daysAgo = 0}) async {
  final food = await app.library.getById(CatalogFixture.broccoliRaw);
  await app.log.logFood(
    food!,
    const Portion.grams(200),
    category: MealCategory.lunch,
    diaryDate: DiaryDate.today().addDays(-daysAgo),
  );
}

void main() {
  testWidgets('search, change the amount, and log to the chosen meal', (
    t,
  ) async {
    final app = await AppHarness.start(t);
    await app.tap(find.byTooltip('Add to breakfast'));
    await t.enterText(find.byType(TextField), 'broccoli');
    await app.settle();
    await app.tap(find.textContaining('Broccoli'));
    await app.type('Amount', '2');
    await app.tap(find.text('Add to breakfast'));

    final entry = app.log.meals.single;
    expect(entry.foodId, CatalogFixture.broccoliRaw);
    expect(entry.category, MealCategory.breakfast);
    expect(entry.servingQuantity, 2);
    expect(find.text('Log food'), findsOneWidget, reason: 'back on the diary');
    await app.stop();
  });

  testWidgets('a double tap logs once', (t) async {
    // Regression: the old log button accepted both taps.
    final app = await AppHarness.start(t);
    await app.tap(find.byTooltip('Add to breakfast'));
    await t.enterText(find.byType(TextField), 'broccoli');
    await app.settle();

    final plus = find.byIcon(Icons.add_circle_outline_rounded).first;
    await t.tap(plus);
    await t.tap(plus);
    await app.settle();
    expect(app.log.meals.length, 1);

    await app.tap(find.textContaining('Broccoli').first);
    final button = find.text('Add to breakfast');
    await t.tap(button);
    await t.tap(button, warnIfMissed: false);
    await app.settle();
    expect(app.log.meals.length, 2);
    await app.stop();
  });

  testWidgets('food added while viewing yesterday is logged to yesterday', (
    t,
  ) async {
    // Regression: it used to go to today, whatever day was on screen.
    final app = await AppHarness.start(t);
    await app.tap(find.byTooltip('Previous day'));
    expect(find.text('Yesterday'), findsOneWidget);
    await app.tap(find.text('Log food'));
    expect(find.textContaining('Yesterday'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'broccoli');
    await app.settle();
    await app.tap(find.byIcon(Icons.add_circle_outline_rounded));

    expect(app.log.history.keys.single, DiaryDate.today().previousDay);
    await app.stop();
  });

  testWidgets('swipe deletes, and Undo brings it back', (t) async {
    final app = await AppHarness.start(t, before: logBroccoli);
    final row = find.widgetWithText(ListTile, app.log.meals.single.foodName);
    await t.ensureVisible(row);
    await t.pump();
    await t.drag(row, const Offset(-380, 0));
    await app.settle();
    expect(app.log.meals, isEmpty);
    expect(row, findsNothing);

    await t.tap(find.text('Undo'));
    await app.settle();
    expect(app.log.meals.length, 1);
    await app.stop();
  });

  testWidgets('editing an amount scales what was logged', (t) async {
    final app = await AppHarness.start(t, before: logBroccoli);
    final before = app.log.meals.single;
    await app.tap(find.textContaining('Broccoli'));
    await app.type('Amount', '100');
    await app.tap(find.text('Save'));

    final after = app.log.meals.single;
    expect(after.id, before.id);
    expect(after.calories, closeTo(before.calories / 2, 1e-9));
    expect(after.updatedAt, isNotNull);
    await app.stop();
  });

  testWidgets('moving an entry to another meal leaves its numbers alone', (
    t,
  ) async {
    final app = await AppHarness.start(t, before: logBroccoli);
    final before = app.log.meals.single;
    await app.tap(find.textContaining('Broccoli'));
    await app.tap(find.widgetWithText(ChoiceChip, 'Dinner'));
    await app.tap(find.text('Save'));
    expect(app.log.meals.single.category, MealCategory.dinner);
    expect(app.log.meals.single.calories, before.calories);
    await app.stop();
  });

  testWidgets('an entry from the first versions can still be edited', (
    t,
  ) async {
    final app = await AppHarness.start(
      t,
      before: (app) => app.log.restoreMeal(
        MealEntry(
          id: 'old',
          foodId: 'whole_egg',
          foodName: 'Whole Egg',
          grams: 100,
          calories: 155,
          protein: 13,
          carbs: 1.1,
          fats: 11,
          processingLevel: 'unprocessed',
          loggedAt: DateTime.now(),
        ),
      ),
    );
    await app.tap(find.text('Whole Egg'));
    await app.type('Amount', '50');
    await app.tap(find.text('Save'));
    expect(app.log.meals.single.calories, closeTo(77.5, 1e-9));
    expect(app.log.meals.single.nutrients, isNull);
    await app.stop();
  });

  testWidgets('quick add needs calories and nothing else', (t) async {
    final app = await AppHarness.start(t);
    await app.tap(find.text('Log food'));
    await app.tap(find.text('Quick add'));
    await app.tap(find.widgetWithText(FilledButton, 'Add to ${_mealNow()}'));
    expect(find.text('Needed'), findsOneWidget);
    await app.type('Calories', '350');
    await app.tap(find.widgetWithText(FilledButton, 'Add to ${_mealNow()}'));
    expect(app.log.meals.single.calories, 350);
    expect(app.log.meals.single.foodName, 'Quick add');
    await app.stop();
  });

  testWidgets('a food made from a label can be logged and found again', (
    t,
  ) async {
    final app = await AppHarness.start(t, withCatalog: false);
    await app.tap(find.byTooltip('Add to breakfast'));
    await app.tap(find.text('Create a food'));
    await app.type('Name', 'Protein bar');
    await app.type('Weight', '60');
    await app.type('Calories', '200');
    await app.type('Protein', '20');
    await app.tap(find.text('Save food'));
    await app.tap(find.text('Add to breakfast'));

    expect(app.log.meals.single.calories, closeTo(200, 1e-9));
    expect(app.log.meals.single.protein, closeTo(20, 1e-9));

    await app.tap(find.byTooltip('Add to breakfast'));
    await t.enterText(find.byType(TextField), 'prot');
    await app.settle();
    expect(find.text('Protein bar'), findsOneWidget);
    await app.stop();
  });

  testWidgets('copying the day before copies that meal only', (t) async {
    final app = await AppHarness.start(
      t,
      before: (app) => logBroccoli(app, daysAgo: 1),
    );
    await app.tap(find.byTooltip('Copy lunch'));
    await app.tap(find.textContaining('Copy from the day before'));
    expect(app.log.meals.single.category, MealCategory.lunch);
    expect(app.log.history.length, 2);
    await app.stop();
  });

  testWidgets('a gram goal that is not exactly 100% can be saved', (t) async {
    // Regression: rounding made most gram goals, even the defaults, unsavable.
    final app = await AppHarness.start(t);
    await app.tap(find.text('Goals'));
    await app.type('Protein', '163');
    expect(find.textContaining('33% of calories'), findsOneWidget);
    await app.type('Protein', '180');
    expect(
      find.textContaining('36% of calories'),
      findsOneWidget,
      reason: 'regression: shares stopped updating after the first edit',
    );
    await app.tap(find.text('Save goals'));
    expect(app.goals.targetProtein, 180);
    await app.stop();
  });

  testWidgets('History opens a day in the diary, and Back returns to today', (
    t,
  ) async {
    final app = await AppHarness.start(
      t,
      before: (app) => logBroccoli(app, daysAgo: 1),
    );
    await app.tap(find.text('History'));
    await app.tap(find.widgetWithText(ListTile, 'Yesterday'));
    expect(app.log.isViewingToday, isFalse);
    expect(find.byType(MealGroupCard), findsWidgets);
    await app.back();
    expect(app.log.isViewingToday, isTrue);
    await app.stop();
  });

  testWidgets('without the food database the diary still works', (t) async {
    final app = await AppHarness.start(t, withCatalog: false);
    await app.tap(find.text('Log food'));
    await t.enterText(find.byType(TextField), 'eggs');
    await app.settle();
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.text('Quick add calories'), findsOneWidget);
    await app.stop();
  });

  testWidgets('repaired storage is explained', (t) async {
    final app = await AppHarness.start(
      t,
      recoveries: const [
        BoxRecovery(
          boxName: 'meals',
          preservedPath: '/x',
          recordsKept: 9,
          damagedRegions: 1,
        ),
      ],
    );
    expect(find.text('Some data was damaged'), findsOneWidget);
    await app.tap(find.text('OK'));
    await app.stop();
  });
}

String _mealNow() =>
    MealCategory.labelFor(MealCategory.defaultForNow()).toLowerCase();
