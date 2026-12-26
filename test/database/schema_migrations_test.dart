// test/database/schema_migrations_test.dart
//
// Migrations touch every user's stored food log on upgrade, so the properties
// that matter are: legacy rows keep the day they always displayed under,
// running twice changes nothing, and nothing is ever deleted.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/database/hive_setup.dart';
import 'package:macro_taco/database/schema_migrations.dart';
import 'package:macro_taco/models/meal_entry.dart';

import '../support/hive_test_harness.dart';

/// Builds an entry in the pre-v1 shape: no diary date stored, exactly as a
/// record written before the field existed decodes today.
MealEntry legacyEntry({required String id, required DateTime loggedAt}) {
  return MealEntry(
    id: id,
    foodId: 'food_$id',
    foodName: 'Food $id',
    grams: 100,
    calories: 200,
    protein: 10,
    carbs: 20,
    fats: 5,
    processingLevel: 'unprocessed',
    loggedAt: loggedAt,
    category: MealCategory.lunch,
    // diaryDateIso deliberately omitted.
  );
}

void main() {
  late HiveTestStore store;

  setUp(() async {
    store = await HiveTestStore.open();
  });

  tearDown(() async {
    await store.dispose();
  });

  group('version tracking', () {
    test('a fresh store reports version 0 before migrating', () {
      expect(SchemaMigrations.storedVersion(), 0);
    });

    test('running migrations records the current version', () async {
      final report = await SchemaMigrations.run();

      expect(report.fromVersion, 0);
      expect(report.toVersion, SchemaMigrations.currentVersion);
      expect(SchemaMigrations.storedVersion(), SchemaMigrations.currentVersion);
    });

    test('the recorded version survives a restart', () async {
      await SchemaMigrations.run();
      await store.restart();

      expect(SchemaMigrations.storedVersion(), SchemaMigrations.currentVersion);
    });
  });

  group('v1 diary date backfill', () {
    test('fills in the diary date derived from the log timestamp', () async {
      await HiveSetup.mealsBox.put(
        'legacy-1',
        legacyEntry(id: 'legacy-1', loggedAt: DateTime(2026, 8, 29, 13)),
      );

      final report = await SchemaMigrations.run();

      expect(report.mealEntriesBackfilled, 1);
      final migrated = HiveSetup.mealsBox.get('legacy-1')!;
      expect(migrated.diaryDateIso, '2026-08-29');
      expect(migrated.diaryDate, const DiaryDate(2026, 8, 29));
    });

    test(
      'the backfilled day matches what the entry already displayed as',
      () async {
        final loggedAt = DateTime(2026, 8, 29, 22, 45);
        await HiveSetup.mealsBox.put(
          'legacy-1',
          legacyEntry(id: 'legacy-1', loggedAt: loggedAt),
        );
        // The day the pre-migration fallback would have shown.
        final expected = DiaryDate.fromDateTime(loggedAt);

        await SchemaMigrations.run();

        expect(HiveSetup.mealsBox.get('legacy-1')!.diaryDate, expected);
      },
    );

    test('preserves every other field on the record', () async {
      final original = legacyEntry(
        id: 'legacy-1',
        loggedAt: DateTime(2026, 8, 29, 13),
      );
      await HiveSetup.mealsBox.put('legacy-1', original);

      await SchemaMigrations.run();

      final migrated = HiveSetup.mealsBox.get('legacy-1')!;
      expect(migrated.id, original.id);
      expect(migrated.foodId, original.foodId);
      expect(migrated.foodName, original.foodName);
      expect(migrated.grams, original.grams);
      expect(migrated.calories, original.calories);
      expect(migrated.protein, original.protein);
      expect(migrated.carbs, original.carbs);
      expect(migrated.fats, original.fats);
      expect(migrated.processingLevel, original.processingLevel);
      expect(migrated.loggedAt, original.loggedAt);
      expect(migrated.category, original.category);
    });

    test('leaves entries that already carry a diary date alone', () async {
      // Deliberately disagrees with loggedAt: the stored value must win.
      final alreadyMigrated = legacyEntry(
        id: 'modern',
        loggedAt: DateTime(2026, 8, 30, 0, 30),
      ).copyWith(diaryDateIso: '2026-08-29');
      await HiveSetup.mealsBox.put('modern', alreadyMigrated);

      final report = await SchemaMigrations.run();

      expect(report.mealEntriesBackfilled, 0);
      expect(HiveSetup.mealsBox.get('modern')!.diaryDateIso, '2026-08-29');
    });

    test('migrates a mixed store, touching only the legacy rows', () async {
      await HiveSetup.mealsBox.put(
        'legacy',
        legacyEntry(id: 'legacy', loggedAt: DateTime(2026, 8, 29, 9)),
      );
      await HiveSetup.mealsBox.put(
        'modern',
        legacyEntry(
          id: 'modern',
          loggedAt: DateTime(2026, 8, 29, 10),
        ).copyWith(diaryDateIso: '2026-01-01'),
      );

      final report = await SchemaMigrations.run();

      expect(report.mealEntriesBackfilled, 1);
      expect(HiveSetup.mealsBox.get('legacy')!.diaryDateIso, '2026-08-29');
      expect(HiveSetup.mealsBox.get('modern')!.diaryDateIso, '2026-01-01');
    });

    test('an empty store migrates cleanly', () async {
      final report = await SchemaMigrations.run();

      expect(report.mealEntriesBackfilled, 0);
      expect(report.toVersion, SchemaMigrations.currentVersion);
    });
  });

  group('idempotency', () {
    test('a second run backfills nothing', () async {
      await HiveSetup.mealsBox.put(
        'legacy-1',
        legacyEntry(id: 'legacy-1', loggedAt: DateTime(2026, 8, 29, 13)),
      );

      final first = await SchemaMigrations.run();
      final second = await SchemaMigrations.run();

      expect(first.mealEntriesBackfilled, 1);
      expect(second.mealEntriesBackfilled, 0);
      expect(second.didMigrate, isFalse);
    });

    test('repeated runs never change the data or lose records', () async {
      await HiveSetup.mealsBox.put(
        'legacy-1',
        legacyEntry(id: 'legacy-1', loggedAt: DateTime(2026, 8, 29, 13)),
      );

      await SchemaMigrations.run();
      final afterFirst = HiveSetup.mealsBox.get('legacy-1')!;

      await SchemaMigrations.run();
      await SchemaMigrations.run();
      final afterThird = HiveSetup.mealsBox.get('legacy-1')!;

      expect(HiveSetup.mealsBox.length, 1);
      expect(afterThird.diaryDateIso, afterFirst.diaryDateIso);
      expect(afterThird.loggedAt, afterFirst.loggedAt);
      expect(afterThird.calories, afterFirst.calories);
    });

    test('re-runs after a restart stay stable', () async {
      await HiveSetup.mealsBox.put(
        'legacy-1',
        legacyEntry(id: 'legacy-1', loggedAt: DateTime(2026, 8, 29, 13)),
      );
      await SchemaMigrations.run();

      await store.restart();
      final report = await SchemaMigrations.run();

      expect(report.mealEntriesBackfilled, 0);
      expect(HiveSetup.mealsBox.length, 1);
    });
  });

  group('forward-only safety', () {
    test('data from a newer build is left completely untouched', () async {
      await HiveSetup.appMetaBox.put(SchemaMigrations.versionKey, 999);
      await HiveSetup.mealsBox.put(
        'future',
        legacyEntry(id: 'future', loggedAt: DateTime(2026, 8, 29, 13)),
      );

      final report = await SchemaMigrations.run();

      expect(report.skippedNewerSchema, isTrue);
      expect(report.mealEntriesBackfilled, 0);
      expect(
        SchemaMigrations.storedVersion(),
        999,
        reason: 'must not downgrade the recorded version',
      );
      expect(
        HiveSetup.mealsBox.get('future')!.diaryDateIso,
        isNull,
        reason: 'must not rewrite records it does not understand',
      );
      expect(HiveSetup.mealsBox.length, 1, reason: 'must not delete records');
    });

    test(
      'a corrupt version marker is treated as unmigrated, not fatal',
      () async {
        await HiveSetup.appMetaBox.put(SchemaMigrations.versionKey, 'garbage');
        await HiveSetup.mealsBox.put(
          'legacy-1',
          legacyEntry(id: 'legacy-1', loggedAt: DateTime(2026, 8, 29, 13)),
        );

        final report = await SchemaMigrations.run();

        expect(report.fromVersion, 0);
        expect(report.mealEntriesBackfilled, 1);
        expect(HiveSetup.mealsBox.length, 1);
      },
    );
  });
}
