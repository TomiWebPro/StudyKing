import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import '../data/adapters/datetime_codec.dart';
import '../../l10n/generated/app_localizations.dart';

String _getDurationDays(int count, AppLocalizations l10n) {
  return l10n.durationDays(count);
}

String _getDurationHours(int count, AppLocalizations l10n) {
  return l10n.durationHours(count);
}

String _getDurationMinutes(int count, AppLocalizations l10n) {
  return l10n.durationMinutes(count);
}

String _getDurationSeconds(int count, AppLocalizations l10n) {
  return l10n.durationSeconds(count);
}

String _getDurationSeparator(AppLocalizations? l10n) {
  return l10n?.durationSeparator ?? ' ';
}

String formatDuration(Duration duration, {bool showDays = false, AppLocalizations? l10n}) {
  if (duration.isNegative) return formatDuration(-duration, showDays: showDays, l10n: l10n);
  final sep = _getDurationSeparator(l10n);
  if (showDays) {
    final days = duration.inDays;
    final hours = duration.inHours.remainder(24);
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (days > 0) {
      return '${_durationPart(days, l10n, _getDurationDays, 'd')}$sep${_durationPart(hours, l10n, _getDurationHours, 'h')}$sep${_durationPart(minutes, l10n, _getDurationMinutes, 'm')}$sep${_durationPart(seconds, l10n, _getDurationSeconds, 's')}';
    } else if (hours > 0) {
      return '${_durationPart(hours, l10n, _getDurationHours, 'h')}$sep${_durationPart(minutes, l10n, _getDurationMinutes, 'm')}$sep${_durationPart(seconds, l10n, _getDurationSeconds, 's')}';
    } else if (minutes > 0) {
      return '${_durationPart(minutes, l10n, _getDurationMinutes, 'm')}$sep${_durationPart(seconds, l10n, _getDurationSeconds, 's')}';
    } else {
      return _durationPart(seconds, l10n, _getDurationSeconds, 's');
    }
  }
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60);
  if (hours > 0) {
    return '${_durationPart(hours, l10n, _getDurationHours, 'h')}$sep${_durationPart(minutes, l10n, _getDurationMinutes, 'm')}$sep${_durationPart(seconds, l10n, _getDurationSeconds, 's')}';
  } else if (minutes > 0) {
    return '${_durationPart(minutes, l10n, _getDurationMinutes, 'm')}$sep${_durationPart(seconds, l10n, _getDurationSeconds, 's')}';
  } else {
    return _durationPart(seconds, l10n, _getDurationSeconds, 's');
  }
}

String _durationPart(int count, AppLocalizations? l10n, String Function(int, AppLocalizations) localized, String fallback) {
  // covariant: l10n is always non-null in production
  if (l10n != null) return localized(count, l10n);
  return '$count$fallback';
}

String formatDate(DateTime? date, {AppLocalizations? l10n, DateTime? now}) {
  // covariant: l10n is always non-null in production (AppLocalizations.of(context) is called upstream)
  final unknown = l10n?.unknown ?? 'Unknown';
  // A persisted timestamp that was missing when restored decodes to the
  // shared epoch sentinel - show the unknown label, never a 1970 date.
  if (date == null || DateTimeCodec.isUnknown(date)) return unknown;
  final today = (now ?? DateTime.now()).dateOnly;
  final sessionDate = date.dateOnly;
  if (sessionDate.isSameDay(today)) {
    return l10n?.today ?? 'Today';
  }
  // Compare calendar days, not elapsed time: on DST-transition days
  // consecutive local midnights are 23h/25h apart, so difference()
  // never equals exactly Duration(days: 1) and an elapsed-time check
  // would miss a session that is exactly one calendar day old.
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  if (sessionDate.isSameDay(yesterday)) {
    return l10n?.yesterday ?? 'Yesterday';
  }
  final l10nLocale = l10n != null ? l10n.localeName : 'en';
  return DateFormat.yMd(l10nLocale).format(date);
}

String formatDurationFromContext(BuildContext context, Duration duration, {bool showDays = false}) {
  final l10n = AppLocalizations.of(context);
  return formatDuration(duration, showDays: showDays, l10n: l10n);
}

String formatTimer(Duration duration, {AppLocalizations? l10n}) {
  if (duration.isNegative) return formatTimer(-duration, l10n: l10n);
  // A clock, not a list of parts like [formatDuration].
  const sep = ':';
  final localeName = l10n?.localeName ?? 'en';
  final h = duration.inHours;
  final m = duration.inMinutes.remainder(60);
  final s = duration.inSeconds.remainder(60);
  final twoDigits = NumberFormat('00', localeName);
  if (h > 0) {
    return '${twoDigits.format(h)}$sep${twoDigits.format(m)}$sep${twoDigits.format(s)}';
  }
  return '${twoDigits.format(m)}$sep${twoDigits.format(s)}';
}

String formatTimerFromContext(BuildContext context, Duration duration) {
  final l10n = AppLocalizations.of(context);
  return formatTimer(duration, l10n: l10n);
}

String formatDateFromContext(BuildContext context, DateTime? date) {
  final l10n = AppLocalizations.of(context);
  return formatDate(date, l10n: l10n);
}

/// Serializes a timestamp for data exports (CSV/JSON/backup artifacts).
///
/// Exports are data, not display: they always carry an explicit UTC
/// offset (`Z`) so an artifact shared off-device stays unambiguous,
/// regardless of the device timezone it was produced in. Localized
/// rendering (PDF, UI) must keep using [formatDate]/[localizedDateTime].
String formatExportTimestamp(DateTime value) =>
    value.toUtc().toIso8601String();

/// Adds [days] calendar days to [date] using local wall-clock
/// arithmetic, so the result names the calendar day that is
/// [days] days after [date]'s local date — even across a DST
/// transition, where consecutive calendar midnights are 23h or
/// 25h apart. `DateTime.add(Duration(days: n))` is elapsed-time
/// arithmetic and can skip (spring-forward) or repeat a local
/// calendar day when the anchor's time-of-day is late enough.
DateTime addCalendarDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days, date.hour, date.minute,
        date.second);

/// Whole calendar days from [b]'s local date to [a]'s local date (`a - b`).
///
/// The computation runs on UTC-normalized dates, so a DST transition
/// (a 23h or 25h calendar day) cannot shift the result the way elapsed-time
/// `difference().inDays` does. This is the single canonical copy of the
/// day-diff that features used to re-derive privately (#479, #1586, #1588).
int calendarDaysBetween(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcA.difference(utcB).inDays;
}

/// The next local occurrence of [hour]:[minute] strictly after [now].
///
/// Uses calendar-day arithmetic (`DateTime(y, m, d + 1, ...)`) instead of
/// adding a fixed 24h duration: the requested wall-clock time is preserved
/// across a DST transition instead of drifting by an hour.
DateTime nextDailyOccurrence(DateTime now, int hour, int minute) {
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  if (today.isAfter(now)) return today;
  return DateTime(now.year, now.month, now.day + 1, hour, minute);
}

/// Local midnight starting the calendar week (Monday) that contains [date].
///
/// This is the one owner of "this calendar week": adherence, session and
/// digest windows all derive from it instead of hand-rolling a rolling
/// 7×24h duration anchored on the wall clock (#1148).
DateTime startOfWeek(DateTime date) =>
    DateTime(date.year, date.month, date.day - (date.weekday - DateTime.monday));

/// Exclusive end (next Monday's local midnight) of the calendar week that
/// contains [date]. A half-open `[startOfWeek, startOfNextWeek)` window keeps
/// consecutive weeks disjoint and is DST-safe because both bounds are
/// calendar midnights.
DateTime startOfNextWeek(DateTime date) => addCalendarDays(startOfWeek(date), 7);

/// Whether [moment] falls in the same local calendar week as [now].
bool isInSameWeek(DateTime moment, DateTime now) {
  final start = startOfWeek(now);
  return !moment.isBefore(start) && moment.isBefore(startOfNextWeek(now));
}

/// Half-open local calendar-day window `[start, end)` containing [now].
///
/// Both bounds are local midnights, so the window is DST-safe (a calendar
/// day can be 23, 24 or 25 hours long) and every instant belongs to exactly
/// one day: an event stamped exactly at midnight is inside its own day, one
/// stamped at the next midnight is not.
({DateTime start, DateTime end}) calendarDayWindow(DateTime now) {
  final start = DateTime(now.year, now.month, now.day);
  return (start: start, end: DateTime(now.year, now.month, now.day + 1));
}

/// Whether [moment] falls inside the calendar-day window of [now]
/// (see [calendarDayWindow]): `[start, end)`.
bool isInCalendarDay(DateTime moment, DateTime now) {
  final window = calendarDayWindow(now);
  return !moment.isBefore(window.start) && moment.isBefore(window.end);
}

extension DateTimeX on DateTime {
  bool isSameDay(DateTime other) =>
      year == other.year && month == other.month && day == other.day;

  DateTime get dateOnly => DateTime(year, month, day);

  /// This instant's local calendar day as a date-only [DateTime].
  ///
  /// Persisted instants can be UTC (ISO-Z strings from restore/import, Hive
  /// round-trips) while the student experiences local days. Day-boundary
  /// decisions must normalize here instead of comparing raw
  /// year/month/day fields of possibly-UTC values (#807).
  DateTime get localCalendarDay => toLocal().dateOnly;

  /// Whether [other] falls on the same local calendar day as this instant.
  ///
  /// Prefer this over [isSameDay] whenever either value may be UTC.
  bool isSameLocalCalendarDay(DateTime other) =>
      localCalendarDay == other.localCalendarDay;
}
/// ISO 8601 week-year and week number (1-53) of the week containing
/// [date].
///
/// Weeks run Monday-Sunday and week 1 is the week containing the
/// year's first Thursday, so the ISO week-year is the calendar year
/// of that Thursday: Monday 2025-12-29 is 2026-W01, not 2025-W01.
/// This is the single implementation every feature should use
/// instead of re-deriving week labels from months or calendar years.
///
/// The arithmetic runs on UTC midnights: [DateTime.difference]
/// measures elapsed time, and between the year's first Thursday and
/// a later Thursday a DST transition makes the span 7k days ± 1h,
/// which truncates to 7k-1 and yields a week number one too few.
/// UTC has no DST, so the day count is exact in every timezone.
({int year, int week}) isoWeekYearAndNumber(DateTime date) {
  final utcDate = DateTime.utc(date.year, date.month, date.day);
  final thursday =
      utcDate.add(Duration(days: DateTime.thursday - utcDate.weekday));
  // 4 January is always in ISO week 1, so the Thursday of its week
  // is the week-1 anchor even when 1 January itself is a Friday or
  // Saturday (whose Thursday falls in the previous year).
  final jan4 = DateTime.utc(thursday.year, 1, 4);
  final firstThursday =
      jan4.add(Duration(days: DateTime.thursday - jan4.weekday));
  return (
    year: thursday.year,
    week: 1 + thursday.difference(firstThursday).inDays ~/ 7,
  );
}
