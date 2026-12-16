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
