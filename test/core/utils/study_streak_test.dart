import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/time_utils.dart';

Session _session({
  required DateTime startTime,
  SessionStatus status = SessionStatus.planned,
  bool completed = false,
  int actualDurationMs = 0,
  DateTime? endTime,
}) {
  return Session(
    id: 's-${startTime.millisecondsSinceEpoch}-$status-$actualDurationMs',
    studentId: 'stu1',
    startTime: startTime,
    endTime: endTime,
    actualDurationMs: actualDurationMs,
    completed: completed,
    status: status,
  );
}

void main() {

  group('sessionQualifiesForStudyStreak (#351 canonical semantics)', () {
    final day = DateTime(2026, 3, 30, 10);

    test('real study with a recorded duration qualifies', () {
      expect(
        sessionQualifiesForStudyStreak(
            _session(startTime: day, actualDurationMs: 60000)),
        isTrue,
      );
    });

    test('explicitly completed session with a real interval qualifies '
        'even when no duration was persisted', () {
      expect(
        sessionQualifiesForStudyStreak(_session(
          startTime: day,
          status: SessionStatus.completed,
          completed: true,
          endTime: day.add(const Duration(minutes: 30)),
        )),
        isTrue,
      );
    });

    test('cancelled session never qualifies, even with a duration', () {
      expect(
        sessionQualifiesForStudyStreak(_session(
          startTime: day,
          status: SessionStatus.cancelled,
          completed: true,
          actualDurationMs: 60000,
        )),
        isFalse,
      );
    });

    test('legacy cancelled lesson (completed:true overloaded, zero '
        'duration, still planned) does not qualify', () {
      expect(
        sessionQualifiesForStudyStreak(_session(
          startTime: day,
          completed: true,
          actualDurationMs: 0,
        )),
        isFalse,
      );
    });

    test('zero-duration planned session does not qualify', () {
      expect(sessionQualifiesForStudyStreak(_session(startTime: day)),
          isFalse);
    });

    test('zero-duration completed session with no interval does not '
        'qualify', () {
      expect(
        sessionQualifiesForStudyStreak(_session(
          startTime: day,
          status: SessionStatus.completed,
          completed: true,
        )),
        isFalse,
      );
    });
  });

  group('currentStreakLength anchor (today-or-yesterday grace)', () {
    final now = DateTime(2026, 3, 30, 12);
    DateTime day(int d) => DateTime(2026, 3, d);

    test('streak ending today', () {
      expect(currentStreakLength({day(30), day(29), day(28)}, now), 3);
    });

    test('streak ending yesterday is preserved (grace)', () {
      expect(currentStreakLength({day(29), day(28)}, now), 2);
    });

    test('latest qualifying day two days ago is stale -> 0', () {
      expect(currentStreakLength({day(28), day(27)}, now), 0);
    });

    test('a gap day breaks the streak', () {
      expect(currentStreakLength({day(30), day(28)}, now), 1);
      expect(currentStreakLength({day(29), day(27)}, now), 1);
    });

    test('DST spring-forward: yesterday-only streak survives '
        '2026-03-29 (23h day in Europe/Berlin)', () {
      // No session today (Mar 30); Mar 29 is the transition day.
      expect(currentStreakLength({day(29), day(28)}, now), 2);
    });

    test('DST fall-back: streak across 2026-10-25 (25h day)', () {
      final fallNow = DateTime(2026, 10, 26, 12);
      expect(
        currentStreakLength(
            {DateTime(2026, 10, 26), DateTime(2026, 10, 25),
             DateTime(2026, 10, 24)},
            fallNow),
        3,
      );
      // Yesterday-only across the fall-back day.
      expect(
        currentStreakLength(
            {DateTime(2026, 10, 25), DateTime(2026, 10, 24)}, fallNow),
        2,
      );
    });

    test('evaluated non-qualifying today breaks the streak (no grace '
        'fallback)', () {
      // Adherence semantics: today already has a (good, for a low
      // streak) evaluated record, so yesterday's low run is over.
      expect(
        currentStreakLength(
          {day(29), day(28)},
          now,
          evaluatedDays: {day(30), day(29), day(28)},
        ),
        0,
      );
    });

    test('unevaluated today keeps the yesterday grace anchor', () {
      expect(
        currentStreakLength(
          {day(29), day(28)},
          now,
          evaluatedDays: {day(29), day(28)},
        ),
        2,
      );
    });

    test('time-of-day on qualifying days is ignored', () {
      expect(
        currentStreakLength(
          {DateTime(2026, 3, 29, 23, 59), DateTime(2026, 3, 28, 0, 1)},
          now,
        ),
        2,
      );
    });
  });

  group('currentStreak rest days (#3372)', () {
    final now = DateTime(2026, 3, 30, 12);
    DateTime day(int d) => DateTime(2026, 3, d);

    test('a rest day without a session does not break the run', () {
      expect(
        currentStreakLength({day(30), day(28)}, now, restDays: {day(29)}),
        2,
      );
    });

    test('a qualifying day on a rest day does not extend the run', () {
      expect(
        currentStreakLength(
          {day(30), day(29), day(28)},
          now,
          restDays: {day(29)},
        ),
        2,
      );
    });

    test('a rest day today is skipped', () {
      expect(
        currentStreakLength({day(29), day(28)}, now, restDays: {day(30)}),
        2,
      );
    });

    test('a rest day at the anchor is walked over', () {
      // No record today: the grace anchor lands on yesterday, a rest
      // day, so the run before it is still current.
      expect(
        currentStreakLength({day(28)}, now, restDays: {day(29)}),
        1,
      );
    });

    test('a rest day today with a legacy record does not trigger the '
        'evaluated-today break', () {
      expect(
        currentStreakDays(
          {day(29), day(28)},
          now,
          evaluatedDays: {day(30)},
          restDays: {day(30)},
        ),
        [day(29), day(28)],
      );
    });

    test('a normal gap day still breaks the run', () {
      expect(
        currentStreakLength({day(30), day(27)}, now, restDays: {day(29)}),
        1,
      );
    });

    test('an evaluated non-rest today still breaks the run', () {
      expect(
        currentStreakLength(
          {day(29), day(28)},
          now,
          evaluatedDays: {day(30)},
        ),
        0,
      );
    });

    test('rest days are never returned as streak days', () {
      expect(
        currentStreakDays({day(30), day(28)}, now, restDays: {day(29)}),
        [day(30), day(28)],
      );
    });
  });

  group('currentStreakDays', () {
    final now = DateTime(2026, 3, 30, 12);

    test('returns newest-first calendar midnights', () {
      final days = currentStreakDays(
        {DateTime(2026, 3, 29, 10), DateTime(2026, 3, 28, 9)},
        now,
      );
      expect(days, [DateTime(2026, 3, 29), DateTime(2026, 3, 28)]);
      for (final d in days) {
        expect(d, d.dateOnly);
      }
    });

    test('returns empty when the anchor day does not qualify', () {
      expect(
        currentStreakDays({DateTime(2026, 3, 27)}, now),
        isEmpty,
      );
    });
  });

  group('qualifyingStudyDays + currentStreakLength over sessions', () {
    test('cancelled today does not extend a real yesterday streak', () {
      final now = DateTime(2026, 6, 15, 12);
      final sessions = [
        _session(
            startTime: DateTime(2026, 6, 13, 10),
            actualDurationMs: 60000),
        _session(
            startTime: DateTime(2026, 6, 14, 10),
            actualDurationMs: 60000),
        _session(
          startTime: DateTime(2026, 6, 15, 10),
          status: SessionStatus.cancelled,
          completed: true,
        ),
      ];
      expect(
        currentStreakLength(qualifyingStudyDays(sessions), now),
        2,
      );
    });
  });

  group('longestStreakLength', () {
    test('longest consecutive run wins; gaps break runs', () {
      final days = {
        DateTime(2026, 3, 1),
        DateTime(2026, 3, 2),
        DateTime(2026, 3, 3),
        // gap on Mar 4
        DateTime(2026, 3, 5),
        DateTime(2026, 3, 6),
      };
      expect(longestStreakLength(days), 3);
    });

    test('empty set -> 0', () {
      expect(longestStreakLength(const {}), 0);
    });
  });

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

    test('a low score today keeps the streak until the day is over (#1589)',
        () {
      // Today's record is a running total, so it cannot break a streak yet.
      final scores = {
        day(3, 10): 0.9,
        day(3, 11): 0.9,
        day(3, 12): 0.17,
      };
      expect(adherenceStreaks(scores, day(3, 12)).current, 2);
      // The same record is a finished low day once the calendar rolls over.
      expect(adherenceStreaks(scores, day(3, 13)).current, 0);
      // Reaching the threshold counts today at once.
      expect(
        adherenceStreaks({...scores, day(3, 12): 0.5}, day(3, 12)).current,
        3,
      );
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

  group('meanScoreByDay', () {
    test('collapses several sessions of one day to their mean', () {
      final scores = meanScoreByDay([
        (date: DateTime(2024, 6, 2, 8), score: 0.9),
        (date: DateTime(2024, 6, 2, 20), score: 0.1),
        (date: DateTime(2024, 6, 1, 12), score: 0.4),
      ]);

      expect(scores[DateTime(2024, 6, 2)], closeTo(0.5, 0.0001));
      expect(scores[DateTime(2024, 6, 1)], closeTo(0.4, 0.0001));
    });

    test('normalizes entry times to calendar midnights', () {
      final scores = meanScoreByDay([
        (date: DateTime(2024, 6, 2, 23, 59), score: 0.2),
      ]);

      expect(scores.keys.single, DateTime(2024, 6, 2));
    });

    test('returns an empty map for no entries', () {
      expect(meanScoreByDay(const []), isEmpty);
    });
  });

  group('lowAdherenceStreakDays', () {
    final now = DateTime(2024, 6, 3, 12);
    DateTime day(int offset) => DateTime(2024, 6, 3 + offset);

    test('partial today does not extend the streak', () {
      // Today is still accumulating sessions: a low score now is not a
      // finished low day.
      final days = lowAdherenceStreakDays({
        day(0): 0.1,
        day(-1): 0.2,
        day(-2): 0.3,
      }, now);

      expect(days, [day(-1), day(-2)]);
    });

    test('finished today at the threshold ends the run', () {
      // A today already at/above the threshold is evaluated as a good
      // day, so the low run is over even though yesterday was low.
      final days = lowAdherenceStreakDays({
        day(0): 0.5,
        day(-1): 0.2,
      }, now);

      expect(days, isEmpty);
    });

    test('absent today keeps yesterday\'s run', () {
      final days = lowAdherenceStreakDays({
        day(-1): 0.2,
        day(-2): 0.4,
      }, now);

      expect(days, [day(-1), day(-2)]);
    });

    test('a gap or a good day breaks the chain', () {
      expect(
        lowAdherenceStreakDays({day(-1): 0.2, day(-3): 0.2}, now),
        [day(-1)],
      );
      expect(
        lowAdherenceStreakDays({day(-1): 0.2, day(-2): 0.8}, now),
        [day(-1)],
      );
    });

    test('a stale run with no record yesterday is not current', () {
      expect(
        lowAdherenceStreakDays({day(-3): 0.2, day(-4): 0.2}, now),
        isEmpty,
      );
    });

    test('honours a custom threshold', () {
      expect(
        lowAdherenceStreakDays({day(-1): 0.6}, now, threshold: 0.7),
        [day(-1)],
      );
      expect(
        lowAdherenceStreakDays({day(-1): 0.6}, now, threshold: 0.5),
        isEmpty,
      );
    });

    test('rest days are neutral in the walk and at the anchor', () {
      // A rest day between two low days does not break the run...
      expect(
        lowAdherenceStreakDays(
          {day(-1): 0.2, day(-2): 0.9, day(-3): 0.2},
          now,
          restDays: {day(-2)},
        ),
        [day(-1), day(-3)],
      );
      // ...and a record written on a rest day today is ignored.
      expect(
        lowAdherenceStreakDays(
          {day(0): 0.1, day(-1): 0.2},
          now,
          restDays: {day(0)},
        ),
        [day(-1)],
      );
    });
  });

  group('Result propagation (#979, failure-as-empty)', () {
    final now = DateTime(2026, 3, 30, 12);

    test('failed session read propagates as failure, never success 0', () {
      final result = currentStreakLengthFromSessionsResult(
        Result<List<Session>>.failure('sessions box closed'),
        now,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'sessions box closed');
      expect(result.data, isNull);
    });

    test('successful empty read is a genuine success 0', () {
      final result = currentStreakLengthFromSessionsResult(
        Result<List<Session>>.success(const []),
        now,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
    });

    test('successful read computes the canonical streak (yesterday '
        'grace, cancelled excluded)', () {
      final result = currentStreakLengthFromSessionsResult(
        Result<List<Session>>.success([
          _session(
              startTime: DateTime(2026, 3, 28, 10),
              actualDurationMs: 60000),
          _session(
              startTime: DateTime(2026, 3, 29, 10),
              actualDurationMs: 60000),
          _session(
            startTime: DateTime(2026, 3, 30, 10),
            status: SessionStatus.cancelled,
            completed: true,
          ),
        ]),
        now,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 2);
    });

    test('generic Result form propagates failure unchanged', () {
      final result = currentStreakLengthFromResult(
        Result<Set<DateTime>>.failure('adherence read failed'),
        now,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'adherence read failed');
    });

    test('generic Result form computes length on success, honouring '
        'evaluatedDays', () {
      final days = {DateTime(2026, 3, 29), DateTime(2026, 3, 28)};
      final ok = currentStreakLengthFromResult(
        Result<Set<DateTime>>.success(days),
        now,
      );
      expect(ok.data, 2);
      final broken = currentStreakLengthFromResult(
        Result<Set<DateTime>>.success(days),
        now,
        evaluatedDays: {DateTime(2026, 3, 30), ...days},
      );
      expect(broken.data, 0);
    });
  });
}
