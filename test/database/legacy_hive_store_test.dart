// test/database/legacy_hive_store_test.dart
//
// Opens a store written by the original `hive` 2.2.3 package.
//
// The app moved to hive_ce, the maintained continuation, which promises the
// same on-disk format. Everyone's diary depends on that promise, so it is
// checked against real bytes rather than trusted: the files under
// test/fixtures/hive_2_2_3 were produced by the old package, before the move,
// and must never be regenerated with the new one.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:macro_taco/database/hive_setup.dart';
import 'package:macro_taco/database/schema_migrations.dart';

void main() {
  late Directory directory;

  setUp(() async {
    // A copy: opening a box may write to it, and the fixture is evidence.
    directory = Directory.systemTemp.createTempSync('taco_legacy_hive_');
    for (final file
        in Directory('test/fixtures/hive_2_2_3').listSync().whereType<File>()) {
      file.copySync('${directory.path}/${file.uri.pathSegments.last}');
    }
    await HiveSetup.initAt(directory.path);
  });

  tearDown(() async {
    await Hive.close();
    directory.deleteSync(recursive: true);
  });

  test('every meal survives, and a deleted one stays deleted', () {
    expect(HiveSetup.mealsBox.keys, unorderedEquals(['legacy-1', 'full-1']));
  });

  test('a fully populated meal reads back field for field', () {
    final meal = HiveSetup.mealsBox.get('full-1')!;

    expect(meal.id, 'full-1');
    expect(meal.foodId, 'usda:sr_legacy:171077');
    expect(meal.foodName, 'Jalapeño crème brûlée 🌮');
    expect(meal.grams, 62.5);
    expect(meal.calories, 187.5);
    expect(meal.protein, 3.25);
    expect(meal.carbs, 20.125);
    expect(meal.fats, 10);
    expect(meal.processingLevel, 'processed');
    expect(meal.loggedAt.toUtc(), DateTime.utc(2026, 3, 5, 21, 15, 30, 123));
    expect(meal.category, 'dinner');
    expect(meal.diaryDate.iso, '2026-03-04');
    expect(meal.updatedAt!.toUtc(), DateTime.utc(2026, 3, 6, 8));
  });

  test('a meal from before diary dates existed still reads and migrates',
      () async {
    final before = HiveSetup.mealsBox.get('legacy-1')!;
    expect(before.diaryDateIso, isNull);
    expect(before.category, isNull);
    expect(before.updatedAt, isNull);

    // The fixture is stamped v1; clear it to stand in for an unmigrated store.
    await HiveSetup.appMetaBox.delete(SchemaMigrations.versionKey);
    final report = await SchemaMigrations.run();

    expect(report.mealEntriesBackfilled, 1);
    expect(
      HiveSetup.mealsBox.get('legacy-1')!.diaryDateIso,
      before.diaryDate.iso,
    );
  });

  test('goals, app metadata and food snapshots read back', () {
    final goals = HiveSetup.goalsBox.get('goals')!;
    expect(goals.calories, 2350);
    expect(goals.protein, 176);
    expect(goals.carbs, 235);
    expect(goals.fats, 78);
    expect(goals.goalMode, 'percent');

    expect(HiveSetup.appMetaBox.get('local_profile_id'), 'fixture-profile');
    expect(HiveSetup.appMetaBox.get(SchemaMigrations.versionKey), 1);

    final food = HiveSetup.foodSnapshotsBox.get('usda:sr_legacy:171077')!;
    expect(food.kcalPer100, 120);
    expect(food.proteinPer100, 22.5);
    expect(food.extendedNutrients, {'sodium': 45.0});
    expect(food.servings.single.description, 'breast');
    expect(food.servings.single.grams, 174);
    expect(food.servings.single.isDefault, isTrue);
  });
}
