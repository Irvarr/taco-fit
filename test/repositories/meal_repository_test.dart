// test/repositories/meal_repository_test.dart
//
// Exercises the real Hive store, not a fake. These tests protect the things
// that would lose or misplace a user's food log: day isolation, stable record
// IDs, survival across restart, and edit/delete behaviour.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/repositories/meal_repository.dart';

import '../support/hive_test_harness.dart';

MealEntry buildEntry({
  required String id,
  required DiaryDate diaryDate,
  DateTime? loggedAt,
  String? category = MealCategory.lunch,
  double calories = 100,
  double grams = 100,
}) {
  return MealEntry(
    id: id,
    foodId: 'food_$id',
    foodName: 'Food $id',
    grams: grams,
    calories: calories,
    protein: 10,
    carbs: 5,
    fats: 2,
    processingLevel: 'unprocessed',
    loggedAt:
        loggedAt ?? diaryDate.toLocalMidnight().add(const Duration(hours: 8)),
    category: category,
    diaryDateIso: diaryDate.iso,
  );
}

void main() {
  late HiveTestStore store;
  late MealRepository repository;

  setUp(() async {
    store = await HiveTestStore.open();
    repository = MealRepository();
  });

  tearDown(() async {
    await store.dispose();
  });

  group('save and read', () {
    test('a saved entry can be read back by ID', () async {
      final entry = buildEntry(
        id: 'a',
        diaryDate: const DiaryDate(2026, 8, 29),
      );
      await repository.addMeal(entry);

      final loaded = repository.getMealById('a');
      expect(loaded, isNotNull);
      expect(loaded!.foodName, 'Food a');
      expect(loaded.calories, 100);
      expect(loaded.diaryDate, const DiaryDate(2026, 8, 29));
    });

    test('an unknown ID returns null rather than throwing', () {
      expect(repository.getMealById('does-not-exist'), isNull);
    });

    test('entries survive a restart', () async {
      await repository.addMeal(
        buildEntry(id: 'a', diaryDate: const DiaryDate(2026, 8, 29)),
      );

      await store.restart();

      final loaded = repository.getMealById('a');
      expect(loaded, isNotNull);
      expect(loaded!.foodName, 'Food a');
      expect(loaded.diaryDate, const DiaryDate(2026, 8, 29));
    });

    test(
      'the record ID is the storage key, so re-adding does not duplicate',
      () async {
        final entry = buildEntry(
          id: 'a',
          diaryDate: const DiaryDate(2026, 8, 29),
        );
        await repository.addMeal(entry);
        await repository.addMeal(entry);

        expect(repository.getAllMeals().length, 1);
      },
    );
  });

  group('date isolation', () {
    setUp(() async {
      await repository.addMeal(
        buildEntry(id: 'd1a', diaryDate: const DiaryDate(2026, 8, 29)),
      );
      await repository.addMeal(
        buildEntry(id: 'd1b', diaryDate: const DiaryDate(2026, 8, 29)),
      );
      await repository.addMeal(
        buildEntry(id: 'd2', diaryDate: const DiaryDate(2026, 8, 30)),
      );
    });

    test('only returns entries for the requested day', () {
      final day1 = repository.getMealsForDate(const DiaryDate(2026, 8, 29));
      final day2 = repository.getMealsForDate(const DiaryDate(2026, 8, 30));

      expect(day1.map((e) => e.id), unorderedEquals(['d1a', 'd1b']));
      expect(day2.map((e) => e.id), ['d2']);
    });

    test('a day with no entries returns an empty list', () {
      expect(repository.getMealsForDate(const DiaryDate(2026, 1, 1)), isEmpty);
    });

    test('deleting from one day leaves other days intact', () async {
      await repository.deleteMeal('d1a');

      expect(
        repository
            .getMealsForDate(const DiaryDate(2026, 8, 29))
            .map((e) => e.id),
        ['d1b'],
      );
      expect(
        repository.getMealsForDate(const DiaryDate(2026, 8, 30)).length,
        1,
      );
    });

    test('the stored diary date decides the day, not the timestamp', () async {
      // Logged after midnight but attributed to the previous diary day.
      await repository.addMeal(
        buildEntry(
          id: 'late-night',
          diaryDate: const DiaryDate(2026, 8, 29),
          loggedAt: DateTime(2026, 8, 30, 0, 20),
        ),
      );

      final day29 = repository.getMealsForDate(const DiaryDate(2026, 8, 29));
      final day30 = repository.getMealsForDate(const DiaryDate(2026, 8, 30));

      expect(day29.map((e) => e.id), contains('late-night'));
      expect(day30.map((e) => e.id), isNot(contains('late-night')));
    });

    test('entries for a day are sorted oldest to newest', () async {
      const day = DiaryDate(2026, 9, 1);
      await repository.addMeal(
        buildEntry(
          id: 'evening',
          diaryDate: day,
          loggedAt: DateTime(2026, 9, 1, 19),
        ),
      );
      await repository.addMeal(
        buildEntry(
          id: 'morning',
          diaryDate: day,
          loggedAt: DateTime(2026, 9, 1, 7),
        ),
      );

      expect(repository.getMealsForDate(day).map((e) => e.id), [
        'morning',
        'evening',
      ]);
    });
  });

  group('grouping by date', () {
    test('groups entries under their diary date, newest first', () async {
      await repository.addMeal(
        buildEntry(id: 'old', diaryDate: const DiaryDate(2026, 8, 28)),
      );
      await repository.addMeal(
        buildEntry(id: 'new1', diaryDate: const DiaryDate(2026, 8, 30)),
      );
      await repository.addMeal(
        buildEntry(id: 'new2', diaryDate: const DiaryDate(2026, 8, 30)),
      );

      final grouped = repository.getMealsGroupedByDate();

      expect(grouped.keys.first, const DiaryDate(2026, 8, 30));
      expect(grouped[const DiaryDate(2026, 8, 30)]!.length, 2);
      expect(grouped[const DiaryDate(2026, 8, 28)]!.length, 1);
    });

    test('an empty store groups to an empty map', () {
      expect(repository.getMealsGroupedByDate(), isEmpty);
    });
  });

  group('update (immutable replacement)', () {
    test('replaces the stored entry under the same ID', () async {
      final original = buildEntry(
        id: 'a',
        diaryDate: const DiaryDate(2026, 8, 29),
        grams: 100,
        calories: 165,
      );
      await repository.addMeal(original);

      await repository.updateMeal(original.copyWith(grams: 200, calories: 330));

      final loaded = repository.getMealById('a')!;
      expect(loaded.grams, 200);
      expect(loaded.calories, 330);
      expect(repository.getAllMeals().length, 1, reason: 'must not duplicate');
    });

    test('an updated entry survives a restart', () async {
      final original = buildEntry(
        id: 'a',
        diaryDate: const DiaryDate(2026, 8, 29),
      );
      await repository.addMeal(original);
      await repository.updateMeal(original.copyWith(grams: 375));

      await store.restart();

      expect(repository.getMealById('a')!.grams, 375);
    });

    test('can move an entry to a different diary day', () async {
      final original = buildEntry(
        id: 'a',
        diaryDate: const DiaryDate(2026, 8, 29),
      );
      await repository.addMeal(original);

      await repository.updateMeal(
        original.copyWith(diaryDateIso: const DiaryDate(2026, 8, 28).iso),
      );

      expect(repository.getMealsForDate(const DiaryDate(2026, 8, 29)), isEmpty);
      expect(
        repository.getMealsForDate(const DiaryDate(2026, 8, 28)).length,
        1,
      );
    });

    test(
      'updating a missing entry throws instead of silently inserting',
      () async {
        final orphan = buildEntry(
          id: 'never-saved',
          diaryDate: const DiaryDate(2026, 8, 29),
        );

        expect(() => repository.updateMeal(orphan), throwsA(isA<StateError>()));
        expect(repository.getAllMeals(), isEmpty);
      },
    );
  });

  group('delete', () {
    test('removes only the targeted entry', () async {
      await repository.addMeal(
        buildEntry(id: 'a', diaryDate: const DiaryDate(2026, 8, 29)),
      );
      await repository.addMeal(
        buildEntry(id: 'b', diaryDate: const DiaryDate(2026, 8, 29)),
      );

      await repository.deleteMeal('a');

      expect(repository.getMealById('a'), isNull);
      expect(repository.getMealById('b'), isNotNull);
    });

    test('deleting an unknown ID is a no-op', () async {
      await repository.addMeal(
        buildEntry(id: 'a', diaryDate: const DiaryDate(2026, 8, 29)),
      );

      await repository.deleteMeal('not-here');

      expect(repository.getAllMeals().length, 1);
    });

    test('a deletion survives a restart', () async {
      await repository.addMeal(
        buildEntry(id: 'a', diaryDate: const DiaryDate(2026, 8, 29)),
      );
      await repository.deleteMeal('a');

      await store.restart();

      expect(repository.getMealById('a'), isNull);
    });
  });

  group('getAllMeals', () {
    test('returns every entry newest first', () async {
      await repository.addMeal(
        buildEntry(
          id: 'older',
          diaryDate: const DiaryDate(2026, 8, 28),
          loggedAt: DateTime(2026, 8, 28, 9),
        ),
      );
      await repository.addMeal(
        buildEntry(
          id: 'newer',
          diaryDate: const DiaryDate(2026, 8, 30),
          loggedAt: DateTime(2026, 8, 30, 9),
        ),
      );

      expect(repository.getAllMeals().map((e) => e.id), ['newer', 'older']);
    });
  });
}
