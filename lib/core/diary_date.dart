// lib/core/diary_date.dart
//
// THE DIARY DATE / EVENT TIMESTAMP CONTRACT
// =========================================
//
// The app deals with two different time concepts. They are NOT interchangeable
// and must never be substituted for one another.
//
//   Diary Date      A logical calendar day, e.g. 2026-08-29. It answers the
//                   question "which nutrition diary day does this belong to?".
//                   It has no time, no timezone, and no instant attached.
//                   Represented by this class and persisted as an ISO
//                   'YYYY-MM-DD' string.
//
//   Event Timestamp A real instant, e.g. "logged at 2026-08-29 07:14:02".
//                   It answers "when did this actually happen?".
//                   Represented by DateTime and persisted as a DateTime.
//
// Why the distinction matters: a DateTime is an instant. Deriving a calendar
// day from an instant depends on the device's current timezone. If the diary
// day were always derived from an instant, then a user who travels across
// timezones would see previously logged food silently move between diary days.
// Storing the diary date explicitly makes a logged entry's day permanent.
//
// Rules:
//   * Never call DateTime.toUtc()/toLocal() to compute a diary day. Use
//     DiaryDate.fromDateTime, which reads local calendar fields.
//   * Never compare diary days with DateTime equality.
//   * Calendar arithmetic (previous/next day) goes through this class, which
//     uses exact integer day arithmetic and is therefore immune to DST.
//
// This class is intentionally free of Flutter and Hive dependencies so it can
// be used by domain code and tested without a Flutter binding.

/// A timezone-independent calendar date used to scope nutrition diary days.
class DiaryDate implements Comparable<DiaryDate> {
  final int year;
  final int month;
  final int day;

  const DiaryDate(this.year, this.month, this.day);

  /// Builds the diary date that [dateTime] falls on according to the *local*
  /// calendar.
  ///
  /// A UTC [dateTime] is converted to local time first, so an instant is always
  /// interpreted the same way the user experienced it. This is the only
  /// sanctioned way to turn an event timestamp into a diary date.
  factory DiaryDate.fromDateTime(DateTime dateTime) {
    final local = dateTime.isUtc ? dateTime.toLocal() : dateTime;
    return DiaryDate(local.year, local.month, local.day);
  }

  /// Today according to the local calendar.
  ///
  /// [now] exists so tests can pin the clock; production callers omit it.
  factory DiaryDate.today([DateTime? now]) =>
      DiaryDate.fromDateTime(now ?? DateTime.now());

  /// Rebuilds a date from a count of days since 1970-01-01.
  ///
  /// Uses Howard Hinnant's civil-from-days algorithm. Exact for all dates in
  /// the proleptic Gregorian calendar, with no DateTime or timezone involved.
  factory DiaryDate.fromEpochDay(int epochDay) {
    final z = epochDay + 719468;
    final era = (z >= 0 ? z : z - 146096) ~/ 146097;
    final doe = z - era * 146097; // [0, 146096]
    final yoe =
        (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365; // [0, 399]
    final y = yoe + era * 400;
    final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100); // [0, 365]
    final mp = (5 * doy + 2) ~/ 153; // [0, 11]
    final d = doy - (153 * mp + 2) ~/ 5 + 1; // [1, 31]
    final m = mp + (mp < 10 ? 3 : -9); // [1, 12]
    return DiaryDate(y + (m <= 2 ? 1 : 0), m, d);
  }

  /// Parses a strict ISO 'YYYY-MM-DD' string.
  ///
  /// Returns null for anything else, including calendar dates that do not
  /// exist (for example 2026-02-30). Never throws — persisted values are
  /// treated as untrusted input.
  static DiaryDate? tryParse(String? iso) {
    if (iso == null || iso.length != 10) return null;
    if (iso.codeUnitAt(4) != 0x2D || iso.codeUnitAt(7) != 0x2D) return null;

    final year = int.tryParse(iso.substring(0, 4));
    final month = int.tryParse(iso.substring(5, 7));
    final day = int.tryParse(iso.substring(8, 10));
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;

    final candidate = DiaryDate(year, month, day);
    // Rejects both non-existent dates and odd spellings such as '+026-01-01',
    // because either would fail to round-trip through the canonical form.
    if (DiaryDate.fromEpochDay(candidate.epochDay) != candidate) return null;
    if (candidate.iso != iso) return null;
    return candidate;
  }

  /// Parses a strict ISO 'YYYY-MM-DD' string, throwing on malformed input.
  ///
  /// Prefer [tryParse] when reading persisted or otherwise untrusted values.
  factory DiaryDate.parse(String iso) {
    final parsed = tryParse(iso);
    if (parsed == null) {
      throw FormatException('Not a valid ISO calendar date', iso);
    }
    return parsed;
  }

  /// Canonical persisted form: 'YYYY-MM-DD'.
  ///
  /// This is the only representation written to storage. It sorts
  /// lexicographically in calendar order and carries no timezone.
  String get iso =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  /// Days since 1970-01-01, using Hinnant's days-from-civil algorithm.
  int get epochDay {
    final y = year - (month <= 2 ? 1 : 0);
    final era = (y >= 0 ? y : y - 399) ~/ 400;
    final yoe = y - era * 400; // [0, 399]
    final doy =
        (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + day - 1; // [0, 365]
    final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy; // [0, 146096]
    return era * 146097 + doe - 719468;
  }

  /// Local midnight for this date.
  ///
  /// Only for display and formatting (for example handing a date to intl's
  /// DateFormat). Never persist the result and never use it for comparisons —
  /// use [iso] and [==] instead.
  DateTime toLocalMidnight() => DateTime(year, month, day);

  /// This date shifted by [days] calendar days. Exact across month, year,
  /// leap-year and DST boundaries because it is pure integer arithmetic.
  DiaryDate addDays(int days) => DiaryDate.fromEpochDay(epochDay + days);

  DiaryDate get previousDay => addDays(-1);

  DiaryDate get nextDay => addDays(1);

  /// Calendar days from [other] to this date. Positive when this is later.
  int differenceInDays(DiaryDate other) => epochDay - other.epochDay;

  bool isBefore(DiaryDate other) => epochDay < other.epochDay;

  bool isAfter(DiaryDate other) => epochDay > other.epochDay;

  @override
  int compareTo(DiaryDate other) => epochDay.compareTo(other.epochDay);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiaryDate &&
          year == other.year &&
          month == other.month &&
          day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => iso;
}
