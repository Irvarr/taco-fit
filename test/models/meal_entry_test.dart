// test/models/meal_entry_test.dart
//
// Covers the two contracts MealEntry carries: how a logged entry resolves its
// diary day (including the legacy fallback), and immutable-replacement edits
// via copyWith.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';
import 'package:macro_taco/models/meal_entry.dart';

MealEntry buildEntry({
  String id = 'entry-1',
  DateTime? loggedAt,
  String? diaryDateIso,
  DateTime? updatedAt,
  double grams = 100,
  String? category = MealCategory.lunch,
}) {
  return MealEntry(
    id: id,
    foodId: 'chicken_breast_raw',
    foodName: 'Chicken Breast (Raw)',
    grams: grams,
    calories: 165,
    protein: 31,
    carbs: 0,
    fats: 3.6,
    processingLevel: 'unprocessed',
    loggedAt: loggedAt ?? DateTime(2026, 8, 29, 12, 30),
    category: category,
    diaryDateIso: diaryDateIso,
    updatedAt: updatedAt,
  );
}

void main() {
  group('diaryDate resolution', () {
    test('uses the stored diary date when present', () {
      final entry = buildEntry(
        loggedAt: DateTime(2026, 8, 29, 23, 45),
        diaryDateIso: '2026-08-29',
      );

      expect(entry.diaryDate, const DiaryDate(2026, 8, 29));
    });

    test('the stored diary date wins over the timestamp', () {
      // These deliberately disagree: an entry logged just after midnight but
      // deliberately attributed to the previous diary day must stay there.
      final entry = buildEntry(
        loggedAt: DateTime(2026, 8, 30, 0, 15),
        diaryDateIso: '2026-08-29',
      );

      expect(entry.diaryDate, const DiaryDate(2026, 8, 29));
      expect(entry.diaryDate, isNot(DiaryDate.fromDateTime(entry.loggedAt)));
    });

    test('falls back to the timestamp for legacy entries', () {
      // An entry written before diaryDateIso existed decodes with null here.
      final entry = buildEntry(
        loggedAt: DateTime(2026, 8, 29, 18),
        diaryDateIso: null,
      );

      expect(entry.diaryDateIso, isNull);
      expect(entry.diaryDate, const DiaryDate(2026, 8, 29));
    });

    test('falls back to the timestamp when the stored value is malformed', () {
      // Corrupted data must not crash a widget build.
      final entry = buildEntry(
        loggedAt: DateTime(2026, 8, 29, 18),
        diaryDateIso: 'not-a-date',
      );

      expect(entry.diaryDate, const DiaryDate(2026, 8, 29));
    });
  });

  group('copyWith', () {
    test('preserves the record ID', () {
      final original = buildEntry(id: 'stable-id');
      final edited = original.copyWith(grams: 250);

      expect(edited.id, 'stable-id');
      expect(edited.grams, 250);
    });

    test('leaves unspecified fields untouched', () {
      final original = buildEntry();
      final edited = original.copyWith(grams: 200);

      expect(edited.foodId, original.foodId);
      expect(edited.foodName, original.foodName);
      expect(edited.calories, original.calories);
      expect(edited.processingLevel, original.processingLevel);
      expect(edited.loggedAt, original.loggedAt);
      expect(edited.category, original.category);
    });

    test('does not mutate the original', () {
      final original = buildEntry(grams: 100);
      original.copyWith(grams: 999, category: MealCategory.dinner);

      expect(original.grams, 100);
      expect(original.category, MealCategory.lunch);
    });

    test('can move an entry to another meal and another diary day', () {
      final original = buildEntry(
        category: MealCategory.lunch,
        diaryDateIso: '2026-08-29',
      );
      final moved = original.copyWith(
        category: MealCategory.dinner,
        diaryDateIso: const DiaryDate(2026, 8, 28).iso,
      );

      expect(moved.category, MealCategory.dinner);
      expect(moved.diaryDate, const DiaryDate(2026, 8, 28));
      expect(moved.id, original.id);
    });

    test('records an edit timestamp', () {
      final original = buildEntry();
      expect(original.updatedAt, isNull);

      final editedAt = DateTime(2026, 8, 30, 9);
      final edited = original.copyWith(grams: 150, updatedAt: editedAt);

      expect(edited.updatedAt, editedAt);
      expect(edited.loggedAt, original.loggedAt);
    });
  });
}
