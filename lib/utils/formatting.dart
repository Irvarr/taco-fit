// lib/utils/formatting.dart
//
// Numbers and dates as the app writes them.

import 'package:intl/intl.dart';

import '../core/diary_date.dart';

final NumberFormat _whole = NumberFormat.decimalPattern();

/// 1850 → "1,850".
String formatWhole(double value) => _whole.format(value.round());

/// Nutrient amounts: decimals only where they mean something.
String formatAmount(double value) {
  if (value == 0) return '0';
  if (value < 0.1) return '<0.1';
  if (value < 10) {
    final text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }
  return formatWhole(value);
}

/// "Today", "Yesterday", or "Thu, Dec 24" with the year when it is not this one.
String formatDay(DiaryDate day, DiaryDate today) {
  if (day == today) return 'Today';
  if (day == today.previousDay) return 'Yesterday';
  return formatDate(day, today);
}

String formatDate(DiaryDate day, DiaryDate today) =>
    DateFormat(day.year == today.year ? 'EEE, MMM d' : 'EEE, MMM d, y')
        .format(day.toLocalMidnight());

/// Reads what someone typed into a number field, accepting a decimal comma.
/// Null when it is not a usable, non-negative number.
double? parseNumber(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  return value == null || !value.isFinite || value < 0 ? null : value;
}
