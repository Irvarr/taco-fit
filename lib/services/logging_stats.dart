// lib/services/logging_stats.dart
//
// How consistently someone logs, and what a typical day looks like.
//
// These reward showing up, never eating less: a day counts because something
// was logged, whatever the total. Nothing here compares intake with a goal.

import '../core/diary_date.dart';
import '../models/meal_entry.dart';

class LoggingStats {
  /// Days in a row with something logged, ending today or yesterday. Today
  /// does not break a streak until it is over.
  final int streak;

  /// Oldest first, ending today; null calories on a day with nothing logged.
  final List<(DiaryDate, double?)> week;

  const LoggingStats._(this.streak, this.week);

  factory LoggingStats.from(
    Map<DiaryDate, List<MealEntry>> history,
    DiaryDate today,
  ) {
    bool logged(DiaryDate day) => history[day]?.isNotEmpty ?? false;

    var streak = 0;
    var day = logged(today) ? today : today.previousDay;
    while (logged(day)) {
      streak++;
      day = day.previousDay;
    }

    return LoggingStats._(streak, <(DiaryDate, double?)>[
      for (var i = 6; i >= 0; i--)
        (
          today.addDays(-i),
          logged(today.addDays(-i))
              ? history[today.addDays(-i)]!.fold<double>(
                  0,
                  (sum, e) => sum + e.calories,
                )
              : null,
        ),
    ]);
  }

  int get daysLogged => week.where((d) => d.$2 != null).length;

  /// Mean of the days that were logged. Days without entries are unknown, not
  /// zero, and are left out. Today is left out too unless it is all there is,
  /// because it is not finished.
  double? get averageCalories {
    final logged = week.where((d) => d.$2 != null).toList();
    if (logged.isEmpty) return null;
    final finished = logged.where((d) => d.$1 != week.last.$1).toList();
    final days = finished.isEmpty ? logged : finished;
    return days.fold<double>(0, (sum, d) => sum + d.$2!) / days.length;
  }
}
