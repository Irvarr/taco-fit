// test/core/diary_date_test.dart
//
// Protects the diary-date contract. Nutrition history, streaks, meal planning
// and analytics all key off calendar days, so a defect here silently
// misattributes food to the wrong day — the kind of bug users notice and
// cannot work around.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/diary_date.dart';

void main() {
  group('DiaryDate construction', () {
    test('reads the local calendar fields of a DateTime', () {
      final date = DiaryDate.fromDateTime(DateTime(2026, 8, 29, 14, 30, 15));
      expect(date, const DiaryDate(2026, 8, 29));
    });

    test('a UTC timestamp is interpreted in local time, not UTC', () {
      // The instant is the same; only the source flag differs. Both must land
      // on whatever local calendar day the user actually experienced.
      final instant = DateTime.utc(2026, 8, 29, 12);
      expect(
        DiaryDate.fromDateTime(instant),
        DiaryDate.fromDateTime(instant.toLocal()),
      );
    });

    test('today() matches the local calendar day', () {
      final now = DateTime.now();
      expect(DiaryDate.today(), DiaryDate(now.year, now.month, now.day));
    });

    test('today() accepts an injected clock', () {
      expect(
        DiaryDate.today(DateTime(2020, 2, 29, 23, 59)),
        const DiaryDate(2020, 2, 29),
      );
    });
  });

  group('midnight boundaries', () {
    test('23:59:59 and 00:00:00 fall on different days', () {
      final lateNight = DiaryDate.fromDateTime(
        DateTime(2026, 8, 29, 23, 59, 59),
      );
      final justAfter = DiaryDate.fromDateTime(DateTime(2026, 8, 30, 0, 0, 0));

      expect(lateNight, const DiaryDate(2026, 8, 29));
      expect(justAfter, const DiaryDate(2026, 8, 30));
      expect(justAfter, lateNight.nextDay);
    });

    test('every instant within a day maps to the same diary date', () {
      const expected = DiaryDate(2026, 8, 29);
      for (final hour in [0, 1, 6, 12, 18, 23]) {
        expect(
          DiaryDate.fromDateTime(DateTime(2026, 8, 29, hour, 30)),
          expected,
          reason: 'hour $hour should not change the diary day',
        );
      }
    });
  });

  group('equality and comparison', () {
    test('same calendar day is equal regardless of instance', () {
      expect(const DiaryDate(2026, 1, 5), const DiaryDate(2026, 1, 5));
      expect(
        const DiaryDate(2026, 1, 5).hashCode,
        const DiaryDate(2026, 1, 5).hashCode,
      );
    });

    test('different days are not equal', () {
      expect(const DiaryDate(2026, 1, 5) == const DiaryDate(2026, 1, 6), false);
      expect(const DiaryDate(2026, 1, 5) == const DiaryDate(2025, 1, 5), false);
    });

    test('works as a map key', () {
      final map = <DiaryDate, int>{const DiaryDate(2026, 1, 5): 1};
      map[const DiaryDate(2026, 1, 5)] = 2;
      expect(map.length, 1);
      expect(map[const DiaryDate(2026, 1, 5)], 2);
    });

    test('orders chronologically', () {
      const earlier = DiaryDate(2026, 1, 5);
      const later = DiaryDate(2026, 3, 1);

      expect(earlier.isBefore(later), isTrue);
      expect(later.isAfter(earlier), isTrue);
      expect(earlier.isBefore(earlier), isFalse);
      expect(earlier.compareTo(later), lessThan(0));

      final dates = [later, earlier]..sort();
      expect(dates, [earlier, later]);
    });
  });

  group('calendar arithmetic', () {
    test('crosses month boundaries', () {
      expect(const DiaryDate(2026, 1, 31).nextDay, const DiaryDate(2026, 2, 1));
      expect(
        const DiaryDate(2026, 3, 1).previousDay,
        const DiaryDate(2026, 2, 28),
      );
    });

    test('crosses year boundaries', () {
      expect(
        const DiaryDate(2026, 12, 31).nextDay,
        const DiaryDate(2027, 1, 1),
      );
      expect(
        const DiaryDate(2027, 1, 1).previousDay,
        const DiaryDate(2026, 12, 31),
      );
    });

    test('handles leap years', () {
      expect(
        const DiaryDate(2024, 2, 28).nextDay,
        const DiaryDate(2024, 2, 29),
      );
      expect(const DiaryDate(2024, 2, 29).nextDay, const DiaryDate(2024, 3, 1));
      // 2100 is not a leap year despite being divisible by 4.
      expect(const DiaryDate(2100, 2, 28).nextDay, const DiaryDate(2100, 3, 1));
    });

    test('addDays is reversible', () {
      const start = DiaryDate(2026, 8, 29);
      expect(start.addDays(45).addDays(-45), start);
      expect(start.addDays(0), start);
    });

    test('differenceInDays counts calendar days', () {
      expect(
        const DiaryDate(
          2026,
          8,
          29,
        ).differenceInDays(const DiaryDate(2026, 8, 22)),
        7,
      );
      expect(
        const DiaryDate(
          2026,
          1,
          1,
        ).differenceInDays(const DiaryDate(2026, 12, 31)),
        -364,
      );
    });

    test('a 7-day window walks back through exactly 7 distinct days', () {
      const today = DiaryDate(2026, 3, 2);
      final week = List.generate(7, (i) => today.addDays(-i));

      expect(week.toSet().length, 7);
      expect(week.last, const DiaryDate(2026, 2, 24));
    });
  });

  group('serialization', () {
    test('iso is zero-padded and canonical', () {
      expect(const DiaryDate(2026, 8, 29).iso, '2026-08-29');
      expect(const DiaryDate(2026, 1, 5).iso, '2026-01-05');
    });

    test('iso strings sort in calendar order', () {
      final isoStrings = [
        const DiaryDate(2026, 12, 1).iso,
        const DiaryDate(2026, 2, 10).iso,
        const DiaryDate(2025, 11, 30).iso,
      ]..sort();

      expect(isoStrings, ['2025-11-30', '2026-02-10', '2026-12-01']);
    });

    test('round-trips through iso', () {
      const original = DiaryDate(2026, 8, 29);
      expect(DiaryDate.parse(original.iso), original);
    });

    test('tryParse rejects malformed input without throwing', () {
      for (final bad in [
        null,
        '',
        '2026-8-29', // not zero-padded
        '2026/08/29',
        '20260829',
        'not-a-date',
        '2026-13-01', // month out of range
        '2026-00-10',
        '2026-02-30', // does not exist
        '2025-02-29', // 2025 is not a leap year
        '2026-08-29T00:00:00',
      ]) {
        expect(
          DiaryDate.tryParse(bad),
          isNull,
          reason: 'should reject ${bad ?? "null"}',
        );
      }
    });

    test('tryParse accepts a real leap day', () {
      expect(DiaryDate.tryParse('2024-02-29'), const DiaryDate(2024, 2, 29));
    });

    test('parse throws on malformed input', () {
      expect(() => DiaryDate.parse('2026-02-30'), throwsFormatException);
    });
  });

  group('epoch day arithmetic', () {
    test('the unix epoch is day zero', () {
      expect(const DiaryDate(1970, 1, 1).epochDay, 0);
    });

    test('round-trips across a wide range of dates', () {
      var date = const DiaryDate(1969, 12, 30);
      for (var i = 0; i < 2000; i++) {
        expect(DiaryDate.fromEpochDay(date.epochDay), date);
        date = date.nextDay;
      }
    });

    test('handles dates before the epoch', () {
      expect(const DiaryDate(1969, 12, 31).epochDay, -1);
      expect(DiaryDate.fromEpochDay(-1), const DiaryDate(1969, 12, 31));
    });
  });

  group('toLocalMidnight', () {
    test('preserves the calendar day it came from', () {
      const date = DiaryDate(2026, 8, 29);
      final midnight = date.toLocalMidnight();

      expect(midnight.year, 2026);
      expect(midnight.month, 8);
      expect(midnight.day, 29);
      expect(midnight.isUtc, isFalse);
      // Converting back must not shift the day.
      expect(DiaryDate.fromDateTime(midnight), date);
    });
  });
}
