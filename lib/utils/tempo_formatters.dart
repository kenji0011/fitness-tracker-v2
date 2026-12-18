import 'package:intl/intl.dart';

/// Shared cached formatters to avoid repeated ICU pattern allocations
/// inside 120Hz `build()` methods and list item builders.
abstract final class TempoFormatters {
  static final NumberFormat integer = NumberFormat('#,###');
  static final DateFormat dateKey = DateFormat('yyyy-MM-dd');
  static final DateFormat shortMonthDay = DateFormat('MMM d');
  static final DateFormat shortWeekdayMonthDay = DateFormat('EEE, MMM d');
  static final DateFormat fullMonthDayYear = DateFormat('MMM d, yyyy');
  static final DateFormat time12h = DateFormat('h:mm a');

  /// Returns `Today`, `Yesterday`, or `EEE, MMM d` for [date].
  static String friendlyDayTitle(DateTime date, {DateTime? nowOverride}) {
    final now = nowOverride ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return shortWeekdayMonthDay.format(target);
  }
}
