import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/adherence_day_aggregator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_utils.dart';

class _FixedClock implements Clock {
  final DateTime fixed;
  _FixedClock(this.fixed);

  @override
  DateTime now() => fixed;
}

AdherenceSession _session(
  DateTime date,
  double score, {
  int plannedQuestions = 0,
  int actualQuestions = 0,
  int plannedMinutes = 0,
  int actualMinutes = 0,
}) {
  return AdherenceSession(
    date: date,
    score: score,
    plannedQuestions: plannedQuestions,
    actualQuestions: actualQuestions,
    plannedMinutes: plannedMinutes,
    actualMinutes: actualMinutes,
  );
}

void main() {
  group('AdherenceDayAggregator.aggregate', () {
    final aggregator = AdherenceDayAggregator();

    test('returns no days when nothing was recorded', () {
      expect(aggregator.aggregate(sessions: const []), isEmpty);
    });

    test('collapses several sessions on one day to one day mean', () {
      final dayA = DateTime(2024, 6, 1);
      final dayB = DateTime(2024, 6, 2);
      final days = aggregator.aggregate(
        sessions: [
          _session(dayA, 0.9),
          _session(dayB, 0.2),
          _session(dayB, 0.2),
          _session(dayB, 0.2),
        ],
      );

      expect(days.length, 2);
      expect(days.first.date, dayA);
      expect(days.first.score, closeTo(0.9, 1e-9));
      expect(days.last.score, closeTo(0.2, 1e-9));
      // Day-weighted: (0.9 + 0.2) / 2, not the raw-row mean 0.375.
      expect(aggregator.averageScore(days), closeTo(0.55, 1e-9));
    });

    test('sums actuals and keeps record planned values without a plan', () {
      final day = DateTime(2024, 6, 1);
      final days = aggregator.aggregate(
        sessions: [
          _session(
            day,
            0.5,
            plannedQuestions: 10,
            actualQuestions: 4,
            plannedMinutes: 30,
            actualMinutes: 12,
          ),
          _session(
            day,
            0.5,
            plannedQuestions: 6,
            actualQuestions: 2,
            plannedMinutes: 20,
            actualMinutes: 8,
          ),
        ],
      );

      expect(days.single.plannedQuestions, 16);
      expect(days.single.plannedMinutes, 50);
      expect(days.single.actualQuestions, 6);
      expect(days.single.actualMinutes, 20);
    });

    test('plan targets win over recorded planned values', () {
      final day = DateTime(2024, 6, 1);
      final days = aggregator.aggregate(
        sessions: [_session(day, 0.5, plannedQuestions: 3, plannedMinutes: 5)],
        planDays: [
          AdherencePlanDay(date: day, targetQuestions: 12, targetMinutes: 45),
        ],
      );

      expect(days.single.plannedQuestions, 12);
      expect(days.single.plannedMinutes, 45);
    });

    test('a rest day is neutral whatever was recorded on it', () {
      final dayA = DateTime(2024, 6, 1);
      final restDay = DateTime(2024, 6, 2);
      final sessions = [
        _session(dayA, 0.6),
        _session(restDay, 1.0),
        _session(restDay, 1.0),
      ];
      final planDays = [AdherencePlanDay(date: restDay, isRestDay: true)];

      final days = aggregator.aggregate(sessions: sessions, planDays: planDays);
      expect(days.length, 2);
      expect(days.last.status, AdherenceDayStatus.rest);
      expect(days.last.isRestDay, isTrue);
      expect(days.last.countsForStats, isFalse);
      expect(aggregator.averageScore(days), closeTo(0.6, 1e-9));

      // Without the rest flag the same records would move the average.
      final withoutPlan = aggregator.aggregate(sessions: sessions);
      expect(aggregator.averageScore(withoutPlan), closeTo(0.8, 1e-9));
    });

    test('classifies met, partial, missed and rest days', () {
      final met = DateTime(2024, 6, 1);
      final partial = DateTime(2024, 6, 2);
      final zero = DateTime(2024, 6, 3);
      final rest = DateTime(2024, 6, 4);
      final days = aggregator.aggregate(
        sessions: [
          _session(met, lowAdherenceThreshold),
          _session(partial, 0.25),
          _session(zero, 0.0),
        ],
        planDays: [AdherencePlanDay(date: rest, isRestDay: true)],
        window: (start: met, end: DateTime(2024, 6, 5)),
      );

      expect(days.map((d) => d.status), [
        AdherenceDayStatus.met,
        AdherenceDayStatus.partial,
        // A recorded day scored zero is a missed day, not progress.
        AdherenceDayStatus.missed,
        AdherenceDayStatus.rest,
      ]);
    });

    test('a window includes missing days as missed', () {
      final start = DateTime(2024, 6, 1);
      final days = aggregator.aggregate(
        sessions: [_session(start, 1.0)],
        planDays: [
          AdherencePlanDay(
            date: DateTime(2024, 6, 2),
            targetQuestions: 10,
            targetMinutes: 30,
          ),
          AdherencePlanDay(date: DateTime(2024, 6, 3), isRestDay: true),
        ],
        window: (start: start, end: DateTime(2024, 6, 4)),
      );

      expect(days.map((d) => d.date), [
        DateTime(2024, 6, 1),
        DateTime(2024, 6, 2),
        DateTime(2024, 6, 3),
      ]);
      expect(days.map((d) => d.status), [
        AdherenceDayStatus.met,
        AdherenceDayStatus.missed,
        AdherenceDayStatus.rest,
      ]);
      expect(days[1].plannedQuestions, 10);
      expect(days[1].plannedMinutes, 30);
      // The rest day is neutral even in a window: mean stays 1.0/2.
      expect(aggregator.averageScore(days), closeTo(0.5, 1e-9));
    });

    test('an open window ends at the end of today from the injected clock', () {
      final clockedAggregator = AdherenceDayAggregator(
        clock: _FixedClock(DateTime(2024, 6, 3, 15, 30)),
      );
      final days = clockedAggregator.aggregate(
        sessions: const [],
        window: (start: DateTime(2024, 6, 1), end: null),
      );

      expect(days.map((d) => d.date), [
        DateTime(2024, 6, 1),
        DateTime(2024, 6, 2),
        DateTime(2024, 6, 3),
      ]);
    });

    test('an empty or inverted window returns no days', () {
      expect(
        aggregator.aggregate(
          sessions: [_session(DateTime(2024, 6, 1), 1.0)],
          window: (start: DateTime(2024, 6, 3), end: DateTime(2024, 6, 1)),
        ),
        isEmpty,
      );
    });
  });

  group('AdherenceDayAggregator.averageScore', () {
    final aggregator = AdherenceDayAggregator();

    test('returns 0.0 when nothing is evaluated', () {
      expect(aggregator.averageScore(const []), 0.0);
      expect(
        aggregator.averageScore([
          AdherenceDay(
            date: _restDate,
            isRestDay: true,
            status: AdherenceDayStatus.rest,
          ),
        ]),
        0.0,
      );
    });
  });
}

final _restDate = DateTime(2024, 6, 1);
