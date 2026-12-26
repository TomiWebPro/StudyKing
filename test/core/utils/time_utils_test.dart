import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

void main() {
  group('formatDuration', () {
    late AppLocalizations l10n;

    setUp(() {
      l10n = AppLocalizationsEn();
    });

    test('formats zero duration', () {
      expect(formatDuration(Duration.zero), '0s');
    });

    test('formats seconds only', () {
      expect(formatDuration(const Duration(seconds: 30)), '30s');
    });

    test('formats single second', () {
      expect(formatDuration(const Duration(seconds: 1)), '1s');
    });

    test('formats multiple seconds', () {
      expect(formatDuration(const Duration(seconds: 45)), '45s');
    });

    test('formats minutes and seconds', () {
      expect(formatDuration(const Duration(minutes: 5, seconds: 30)), '5m 30s');
    });

    test('formats single minute', () {
      expect(formatDuration(const Duration(minutes: 1)), '1m 0s');
    });

    test('formats multiple minutes', () {
      expect(formatDuration(const Duration(minutes: 30)), '30m 0s');
    });

    test('formats hours minutes and seconds', () {
      expect(
          formatDuration(const Duration(hours: 1, minutes: 30, seconds: 45), l10n: l10n),
          '1h 30m 45s');
    });

    test('formats single hour', () {
      expect(formatDuration(const Duration(hours: 1), l10n: l10n), '1h 0m 0s');
    });

    test('formats multiple hours', () {
      expect(formatDuration(const Duration(hours: 3, minutes: 15), l10n: l10n), '3h 15m 0s');
    });

    test('formats negative duration as positive', () {
      expect(formatDuration(const Duration(hours: -2), l10n: l10n), '2h 0m 0s');
    });

    group('showDays = true', () {
      test('formats days hours minutes seconds', () {
        expect(
            formatDuration(
              const Duration(days: 2, hours: 3, minutes: 30, seconds: 15),
              showDays: true,
              l10n: l10n,
            ),
            '2d 3h 30m 15s');
      });

      test('formats single day', () {
        expect(
            formatDuration(const Duration(days: 1, hours: 0), showDays: true, l10n: l10n),
            '1d 0h 0m 0s');
      });

      test('formats days hours minutes without seconds', () {
        expect(
            formatDuration(
              const Duration(days: 1, hours: 2, minutes: 30),
              showDays: true,
              l10n: l10n,
            ),
            '1d 2h 30m 0s');
      });

      test('formats without days when less than a day', () {
        expect(
            formatDuration(
              const Duration(hours: 5, minutes: 30, seconds: 15),
              showDays: true,
              l10n: l10n,
            ),
            '5h 30m 15s');
      });
    });
  });

  group('formatDate', () {
    setUpAll(() async {
      await initializeDateFormatting();
    });

    test('returns unknown for null date', () {
      expect(formatDate(null), 'Unknown');
    });

    test('returns Today for current date', () {
      final now = DateTime.now();
      expect(formatDate(now), 'Today');
    });

    test('returns Yesterday for previous day', () {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      expect(formatDate(yesterday), 'Yesterday');
    });

    test('returns Yesterday when midnights are 23h apart (DST spring-forward)', () {
      // On a DST spring-forward day, consecutive local midnights are 23h
      // apart, so DateTime.difference never equals Duration(days: 1).
      // Simulate that elapsed time explicitly so the regression is
      // deterministic in any test timezone.
      final today = DateTime(2025, 3, 31); // Monday after the transition
      final session = today.subtract(const Duration(hours: 23)); // 2025-03-30 01:00
      final l10n = AppLocalizationsEn();
      expect(formatDate(session, l10n: l10n, now: today), l10n.yesterday);
    });

    test('returns Yesterday for exactly one calendar day before a given now', () {
      final today = DateTime(2025, 11, 3);
      final session = DateTime(2025, 11, 2);
      final l10n = AppLocalizationsEn();
      expect(formatDate(session, l10n: l10n, now: today), l10n.yesterday);
    });

    test('returns formatted date for two calendar days before a given now', () {
      final today = DateTime(2025, 3, 31);
      final session = today.subtract(const Duration(hours: 47)); // 2025-03-29 01:00
      final l10n = AppLocalizationsEn();
      final formatted = formatDate(session, l10n: l10n, now: today);
      expect(formatted, isNot(l10n.yesterday));
      expect(formatted, contains('2025'));
    });

    test('returns formatted date for older dates', () {
      final date = DateTime(2025, 6, 15);
      expect(formatDate(date), '6/15/2025');
    });

    test('returns localized Today when l10n provided', () {
      final now = DateTime.now();
      final l10n = AppLocalizationsEn();
      expect(formatDate(now, l10n: l10n), l10n.today);
    });

    test('returns localized Yesterday when l10n provided', () {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final l10n = AppLocalizationsEn();
      expect(formatDate(yesterday, l10n: l10n), l10n.yesterday);
    });

    test('returns Unknown for null date with l10n', () {
      final l10n = AppLocalizationsEn();
      expect(formatDate(null, l10n: l10n), l10n.unknown);
    });

    test('returns Unknown for the restored-timestamp sentinel, never 1970', () {
      final l10n = AppLocalizationsEn();
      final sentinel = DateTimeCodec.unknown;
      expect(formatDate(sentinel, l10n: l10n), l10n.unknown);
      expect(formatDate(sentinel), 'Unknown');
    });

    test('returns formatted date for future date (tomorrow)', () {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(formatDate(tomorrow), isNot('Today'));
      expect(formatDate(tomorrow), isNot('Yesterday'));
      expect(formatDate(tomorrow), isNot('Unknown'));
    });

    test('returns formatted date for future date (next week)', () {
      final nextWeek = DateTime.now().add(const Duration(days: 7));
      expect(formatDate(nextWeek), isNot('Today'));
      expect(formatDate(nextWeek), isNot('Yesterday'));
    });

    test('returns formatted date for future date (next year)', () {
      final nextYear = DateTime.now().add(const Duration(days: 365));
      final formatted = formatDate(nextYear);
      expect(formatted, contains('${nextYear.year}'));
    });

    test('returns formatted date for future date with l10n', () {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final l10n = AppLocalizationsEn();
      final formatted = formatDate(tomorrow, l10n: l10n);
      expect(formatted, isNot(l10n.today));
      expect(formatted, isNot(l10n.yesterday));
      expect(formatted, isNot(l10n.unknown));
    });

  });


  group('formatExportTimestamp', () {
    test('keeps UTC timestamps as ISO-8601 with an explicit Z', () {
      expect(
        formatExportTimestamp(DateTime.utc(2026, 1, 2, 3, 4, 5)),
        '2026-01-02T03:04:05.000Z',
      );
    });

    test('converts local timestamps to UTC and always marks them with Z', () {
      final local = DateTime(2026, 1, 2, 3, 4, 5);
      expect(formatExportTimestamp(local), local.toUtc().toIso8601String());
      // Dart only appends `Z` to UTC values, so a local value must be
      // converted: an export carrying no offset is ambiguous off-device.
      expect(formatExportTimestamp(local), endsWith('Z'));
    });

    test('preserves the instant', () {
      final local = DateTime(2026, 6, 1, 12, 30);
      expect(
        DateTime.parse(formatExportTimestamp(local)).isAtSameMomentAs(local),
        isTrue,
      );
    });
  });


  group('calendarDaysBetween', () {
    test('counts whole calendar days', () {
      expect(calendarDaysBetween(DateTime(2026, 1, 5), DateTime(2026, 1, 1)), 4);
    });

    test('ignores time of day', () {
      expect(
        calendarDaysBetween(
          DateTime(2026, 6, 2, 0, 1),
          DateTime(2026, 6, 1, 23, 59),
        ),
        1,
      );
    });

    test('is unaffected by a 23h/25h DST calendar day', () {
      // Spring-forward date pair: the elapsed time between the two local
      // midnights can be 23h in a DST zone, but the calendar difference is
      // exactly one day in every timezone.
      expect(calendarDaysBetween(DateTime(2026, 3, 29), DateTime(2026, 3, 28)), 1);
      expect(calendarDaysBetween(DateTime(2026, 10, 25), DateTime(2026, 10, 24)), 1);
    });

    test('is negative when the first date is earlier', () {
      expect(calendarDaysBetween(DateTime(2026, 1, 1), DateTime(2026, 1, 5)), -4);
    });
  });

  group('nextDailyOccurrence', () {
    test('returns today when the time is still ahead', () {
      expect(
        nextDailyOccurrence(DateTime(2026, 6, 1, 8), 9, 0),
        DateTime(2026, 6, 1, 9),
      );
    });

    test('rolls to tomorrow when the time has passed', () {
      expect(
        nextDailyOccurrence(DateTime(2026, 6, 1, 10), 9, 0),
        DateTime(2026, 6, 2, 9),
      );
    });

    test('rolls to the next month using calendar arithmetic', () {
      expect(
        nextDailyOccurrence(DateTime(2026, 1, 31, 10), 9, 0),
        DateTime(2026, 2, 1, 9),
      );
    });

    test('keeps the wall-clock hour on the day after a spring-forward date', () {
      // 2026-03-29 is the EU spring-forward date. The returned local time is
      // still 09:00 regardless of the test process timezone: the target is
      // built from calendar fields, never by adding 24 hours.
      final next = nextDailyOccurrence(DateTime(2026, 3, 28, 10, 30), 9, 0);
      expect(next, DateTime(2026, 3, 29, 9, 0));
      expect(next.hour, 9);
    });
  });

  group('calendar week window', () {
    test('startOfWeek is the Monday midnight of the containing week', () {
      // 2026-06-03 is a Wednesday.
      expect(startOfWeek(DateTime(2026, 6, 3, 15, 30)), DateTime(2026, 6, 1));
    });

    test('Sunday belongs to the week that started the previous Monday', () {
      expect(startOfWeek(DateTime(2026, 6, 7, 23, 59)), DateTime(2026, 6, 1));
    });

    test('startOfNextWeek is the following Monday midnight', () {
      expect(startOfNextWeek(DateTime(2026, 6, 3)), DateTime(2026, 6, 8));
    });

    test('isInSameWeek is half-open: first Monday in, next Monday out', () {
      final now = DateTime(2026, 6, 3, 12);
      expect(isInSameWeek(DateTime(2026, 6, 1), now), isTrue);
      expect(isInSameWeek(DateTime(2026, 6, 7, 23, 59), now), isTrue);
      expect(isInSameWeek(DateTime(2026, 6, 8), now), isFalse);
      expect(isInSameWeek(DateTime(2026, 5, 31, 23, 59), now), isFalse);
    });

    test('a week spanning a DST transition still spans seven calendar days', () {
      // 2026-03-29 is the EU spring-forward Sunday: both bounds are calendar
      // midnights, so the window does not shrink to 167 hours.
      final now = DateTime(2026, 3, 31);
      final start = startOfWeek(now);
      final end = startOfNextWeek(now);
      expect(calendarDaysBetween(end, start), 7);
    });
  });

  group('calendar day window (#349)', () {
    test('spans the local day containing now', () {
      final window = calendarDayWindow(DateTime(2026, 12, 19, 13, 45, 30));
      expect(window.start, DateTime(2026, 12, 19));
      expect(window.end, DateTime(2026, 12, 20));
    });

    test('normalises across month and year ends', () {
      final window = calendarDayWindow(DateTime(2026, 12, 31, 23, 59));
      expect(window.start, DateTime(2026, 12, 31));
      expect(window.end, DateTime(2027, 1, 1));
    });

    test('is half-open: midnight belongs to its day, next midnight does not',
        () {
      final now = DateTime(2026, 12, 19, 12);
      expect(isInCalendarDay(DateTime(2026, 12, 19), now), isTrue);
      expect(isInCalendarDay(DateTime(2026, 12, 19, 23, 59, 59), now), isTrue);
      expect(isInCalendarDay(DateTime(2026, 12, 20), now), isFalse);
      expect(isInCalendarDay(DateTime(2026, 12, 18, 23, 59, 59), now),
          isFalse);
    });

    test('a DST-transition day still contains exactly one midnight', () {
      // 2026-03-29 is the EU spring-forward Sunday (23h local day).
      final now = DateTime(2026, 3, 29, 12);
      final window = calendarDayWindow(now);
      expect(window.start, DateTime(2026, 3, 29));
      expect(window.end, DateTime(2026, 3, 30));
      expect(isInCalendarDay(DateTime(2026, 3, 29), now), isTrue);
      expect(isInCalendarDay(DateTime(2026, 3, 30), now), isFalse);
    });
  });

  group('DateTimeX.isSameDay', () {
    test('returns true for same day', () {
      final date1 = DateTime(2026, 1, 15, 10, 30);
      final date2 = DateTime(2026, 1, 15, 22, 45);
      expect(date1.isSameDay(date2), isTrue);
    });

    test('returns false for different days same month', () {
      final date1 = DateTime(2026, 1, 15);
      final date2 = DateTime(2026, 1, 20);
      expect(date1.isSameDay(date2), isFalse);
    });

    test('returns false for different months', () {
      final date1 = DateTime(2026, 1, 15);
      final date2 = DateTime(2026, 2, 15);
      expect(date1.isSameDay(date2), isFalse);
    });

    test('returns false for different years', () {
      final date1 = DateTime(2025, 6, 15);
      final date2 = DateTime(2026, 6, 15);
      expect(date1.isSameDay(date2), isFalse);
    });

    test('returns true for same date different times', () {
      final date1 = DateTime(2026, 3, 10, 0, 0, 0);
      final date2 = DateTime(2026, 3, 10, 23, 59, 59);
      expect(date1.isSameDay(date2), isTrue);
    });

    test('returns true for UTC and local same day', () {
      final utc = DateTime.utc(2026, 6, 15, 12, 0, 0);
      final local = DateTime(2026, 6, 15, 8, 0, 0);
      expect(utc.isSameDay(local), isTrue);
    });

    test('returns false for UTC midnight crossing next day local', () {
      final utcLate = DateTime.utc(2026, 1, 15, 23, 30, 0);
      final local = DateTime(2026, 1, 16, 2, 0, 0);
      expect(utcLate.isSameDay(local), isFalse);
    });

    test('returns true for same UTC date regardless of time', () {
      final date1 = DateTime.utc(2026, 12, 25, 0, 0, 0);
      final date2 = DateTime.utc(2026, 12, 25, 23, 59, 59);
      expect(date1.isSameDay(date2), isTrue);
    });
  });

  group('DateTimeX.localCalendarDay', () {
    test('is the local date-only value of the instant', () {
      final instant = DateTime.utc(2026, 3, 10, 23, 30);
      final local = instant.toLocal();
      expect(
        instant.localCalendarDay,
        DateTime(local.year, local.month, local.day),
      );
      expect(instant.localCalendarDay.hour, 0);
    });

    test('one instant written as UTC and as local is one local day', () {
      final localLate = DateTime(2026, 6, 15, 23, 30);
      final utcForm = localLate.toUtc();
      expect(localLate.isSameLocalCalendarDay(utcForm), isTrue);
      expect(utcForm.localCalendarDay, localLate.localCalendarDay);
    });

    test('a UTC blackout matches the same local calendar day', () {
      final blackout = DateTime.utc(2026, 1, 15);
      final local = blackout.toLocal();
      expect(
        blackout.isSameLocalCalendarDay(DateTime(local.year, local.month, local.day, 8)),
        isTrue,
      );
    });

    test('25 hours apart is never the same local day', () {
      final start = DateTime(2026, 5, 1, 9);
      expect(
        start.isSameLocalCalendarDay(start.add(const Duration(hours: 25))),
        isFalse,
      );
    });

    test('different local days do not match', () {
      expect(
        DateTime(2026, 5, 1).isSameLocalCalendarDay(DateTime(2026, 5, 2)),
        isFalse,
      );
    });
  });

  group('isoWeekYearAndNumber', () {
    // Fixed known ISO 8601 values (verified against a calendar):
    // the year boundary is where week labels usually go wrong.
    final cases = <DateTime, (int, int)>{
      DateTime(2025, 12, 29): (2026, 1), // Monday of 2026-W01
      DateTime(2025, 12, 28): (2025, 52),
      DateTime(2026, 1, 1): (2026, 1),
      DateTime(2026, 1, 5): (2026, 2),
      DateTime(2021, 1, 1): (2020, 53),
      DateTime(2021, 1, 4): (2021, 1),
      DateTime(2020, 12, 31): (2020, 53),
      DateTime(2016, 1, 1): (2015, 53),
      DateTime(2017, 1, 1): (2016, 52),
      DateTime(2024, 12, 30): (2025, 1),
      DateTime(2026, 10, 5): (2026, 41),
      DateTime(2026, 12, 31): (2026, 53),
      DateTime(2027, 1, 1): (2026, 53),
    };

    cases.forEach((date, expected) {
      test('${date.toIso8601String()} is '
          '${expected.$1}-W${expected.$2.toString().padLeft(2, '0')}', () {
        final iso = isoWeekYearAndNumber(date);
        expect(iso.year, expected.$1);
        expect(iso.week, expected.$2);
      });
    });

    test('is stable across a spring-forward DST transition', () {
      // Europe/Berlin springs forward on 2026-03-29: the week
      // containing it is still W13 and the next Monday starts W14.
      // The date components are what matter, so a time of day on
      // the transition day must not shift the label.
      expect(isoWeekYearAndNumber(DateTime(2026, 3, 29)).week, 13);
      expect(isoWeekYearAndNumber(DateTime(2026, 3, 30)).week, 14);
      expect(isoWeekYearAndNumber(DateTime(2026, 10, 25)).week, 43);
    });

    test('ignores the time of day', () {
      final midnight = isoWeekYearAndNumber(DateTime(2026, 1, 1));
      final lateEvening = isoWeekYearAndNumber(DateTime(2026, 1, 1, 23, 59));
      expect(lateEvening.year, midnight.year);
      expect(lateEvening.week, midnight.week);
    });
  });
}