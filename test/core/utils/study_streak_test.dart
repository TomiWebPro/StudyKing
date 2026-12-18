import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/study_streak.dart';

void main() {
  // Every date below is a local calendar midnight (or normalized to one
  // by the walk), so the tests hold in every timezone, DST or not.
  DateTime day(int month, int day) => DateTime(2026, month, day);

  group('adherenceStreaks current', () {
    test('counts consecutive good days ending today', () {
      final streaks = adherenceStreaks({
        day(3, 10): 0.9,
        day(3, 11): 0.8,
        day(3, 12): 0.7,
      }, day(3, 12));
      expect(streaks.current, 3);
    });

    test('missing today is in-progress grace', () {
      // Today has no record yet, so yesterday's run is still current.
      final streaks = adherenceStreaks({
        day(3, 10): 0.9,
        day(3, 11): 0.9,
      }, day(3, 12));
      expect(streaks.current, 2);
    });

    test('a missing day before today breaks the current streak', () {
      // Stale records from weeks ago must never surface as current.
      final streaks = adherenceStreaks({
        day(3, 1): 0.9,
        day(3, 2): 0.9,
      }, day(3, 12));
      expect(streaks.current, 0);
    });

    test('a low score today breaks the streak even on today', () {
      // A record evaluates its day: a half-done day today is a real
      // low day, not an in-progress day.
      final streaks = adherenceStreaks({
        day(3, 10): 0.9,
        day(3, 11): 0.9,
        day(3, 12): 0.1,
      }, day(3, 12));
      expect(streaks.current, 0);
    });

    test('a rest day without a session does not break the streak', () {
      final streaks = adherenceStreaks(
        {day(3, 10): 0.9, day(3, 12): 0.9},
        day(3, 12),
        restDays: {day(3, 11)},
      );
      expect(streaks.current, 2);
    });

    test('a score on a rest day does not extend the streak', () {
      // Rest days are neutral whatever was recorded on them.
      final streaks = adherenceStreaks(
        {day(3, 10): 0.9, day(3, 11): 1.0, day(3, 12): 0.9},
        day(3, 12),
        restDays: {day(3, 11)},
      );
      expect(streaks.current, 2);
    });

    test('a rest day today is skipped', () {
      final streaks = adherenceStreaks(
        {day(3, 11): 0.9},
        day(3, 12),
        restDays: {day(3, 12)},
      );
      expect(streaks.current, 1);
    });

    test('a non-rest gap after rest days still breaks the streak', () {
      final streaks = adherenceStreaks(
        {day(3, 10): 0.9},
        day(3, 15),
        restDays: {day(3, 12), day(3, 13), day(3, 14)},
      );
      // 15 missing (grace) -> 14,13,12 rest -> 11 missing: break.
      expect(streaks.current, 0);
    });

    test('walks across a month boundary by calendar construction', () {
      final streaks = adherenceStreaks({
        day(2, 28): 0.9,
        day(3, 1): 0.9,
      }, day(3, 1));
      expect(streaks.current, 2);
    });

    test('walks across a DST transition', () {
      // 2026-03-29 is a 23h calendar day in DST timezones; calendar
      // construction must still step to the right day.
      final streaks = adherenceStreaks({
        day(3, 28): 0.9,
        day(3, 29): 0.9,
        day(3, 30): 0.9,
      }, day(3, 30));
      expect(streaks.current, 3);
    });

    test('respects a custom threshold', () {
      final streaks = adherenceStreaks(
        {day(3, 10): 0.7, day(3, 11): 0.7},
        day(3, 11),
        threshold: 0.8,
      );
      expect(streaks.current, 0);
    });

    test('normalizes keys that carry a time of day', () {
      final streaks = adherenceStreaks({
        DateTime(2026, 3, 10, 22, 15): 0.9,
        DateTime(2026, 3, 11, 8): 0.9,
      }, DateTime(2026, 3, 11, 12));
      expect(streaks.current, 2);
    });
  });

  group('adherenceStreaks best', () {
    test('is the longest run of good days', () {
      final streaks = adherenceStreaks({
        day(3, 1): 0.9,
        day(3, 2): 0.9,
        day(3, 3): 0.9,
        day(3, 5): 0.9,
        day(3, 6): 0.9,
      }, day(3, 12));
      expect(streaks.best, 3);
    });

    test('bridges rest days', () {
      final streaks = adherenceStreaks(
        {day(3, 10): 0.9, day(3, 12): 0.9},
        day(3, 12),
        restDays: {day(3, 11)},
      );
      expect(streaks.best, 2);
    });

    test('a score on a rest day is not a run day', () {
      // Both walks apply the same rest-day rule: the perfect score on
      // the rest day is neutral, so the run is Mar 10 + Mar 12 = 2.
      final streaks = adherenceStreaks(
        {day(3, 10): 0.9, day(3, 11): 1.0, day(3, 12): 0.9},
        day(3, 12),
        restDays: {day(3, 11)},
      );
      expect(streaks.best, 2);
      expect(streaks.current, 2);
    });

    test('a non-rest gap breaks the run', () {
      final streaks = adherenceStreaks({
        day(3, 10): 0.9,
        day(3, 12): 0.9,
      }, day(3, 12));
      expect(streaks.best, 1);
    });

    test('a low day breaks the run', () {
      final streaks = adherenceStreaks({
        day(3, 10): 0.9,
        day(3, 11): 0.1,
        day(3, 12): 0.9,
      }, day(3, 12));
      expect(streaks.best, 1);
    });

    test('bridges several rest days in a row', () {
      final streaks = adherenceStreaks(
        {day(3, 10): 0.9, day(3, 14): 0.9},
        day(3, 14),
        restDays: {day(3, 11), day(3, 12), day(3, 13)},
      );
      expect(streaks.best, 2);
    });

    test('bridges a month boundary', () {
      final streaks = adherenceStreaks({
        day(2, 27): 0.9,
        day(2, 28): 0.9,
        day(3, 1): 0.9,
      }, day(3, 1));
      expect(streaks.best, 3);
    });

    test('is zero for no evaluated days', () {
      final streaks = adherenceStreaks(const {}, day(3, 12));
      expect(streaks.current, 0);
      expect(streaks.best, 0);
    });
  });
}
