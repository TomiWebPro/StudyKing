import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/redistribution_window.dart';

PersonalLearningPlan _plan({
  required List<DailyPlan> dailyPlans,
  Map<String, dynamic>? metadata,
  double targetMinutesPerDay = 30,
}) {
  return PersonalLearningPlan(
    studentId: 'test-student',
    generatedAt: DateTime(2026, 3, 1),
    dailyPlans: dailyPlans,
    summary: PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0,
      focusAreas: const [],
    ),
    recommendations: const [],
    targetMinutesPerDay: targetMinutesPerDay,
    metadata: metadata,
  );
}

DailyPlan _day(DateTime date, {int targetMinutes = 60, bool isRestDay = false}) {
  return DailyPlan(
    date: date,
    dayNumber: 1,
    priorityTopics: const [],
    reviewQuestionIds: const [],
    stretchGoalQuestionIds: const [],
    targetQuestions: 10,
    targetMinutes: targetMinutes,
    isRestDay: isRestDay,
  );
}

void main() {
  final today = DateTime(2026, 3, 10, 18, 30);

  group('RedistributionWindow.compute', () {
    test('takes the first remaining non-rest days, capped per day', () {
      final plan = _plan(dailyPlans: [
        _day(DateTime(2026, 3, 9)), // past
        _day(DateTime(2026, 3, 11), targetMinutes: 60),
        _day(DateTime(2026, 3, 12), targetMinutes: 40),
        _day(DateTime(2026, 3, 13), isRestDay: true),
        _day(DateTime(2026, 3, 14), targetMinutes: 120),
      ]);

      final window = RedistributionWindow.compute(
        plan,
        today: today,
        strategy: 'days:2',
        absenceDays: 1,
      );

      expect(window.dayIndexes, [1, 2]);
      expect(window.caps, [30, 20]); // half of each day's own target
      expect(window.capacity, 50);
    });

    test('widens the window for a long absence but never past remaining days',
        () {
      final plan = _plan(dailyPlans: [
        for (var i = 1; i <= 6; i++) _day(DateTime(2026, 3, 10 + i)),
      ]);

      final window = RedistributionWindow.compute(
        plan,
        today: today,
        strategy: 'days:2',
        absenceDays: 4,
      );

      expect(window.dayIndexes.length, 4);
      expect(window.dayIndexes, [0, 1, 2, 3]);
    });

    test('caps each day at a minimum of 15 minutes', () {
      final plan = _plan(dailyPlans: [
        _day(DateTime(2026, 3, 11), targetMinutes: 10),
      ]);

      final window = RedistributionWindow.compute(
        plan,
        today: today,
        strategy: 'days:3',
        absenceDays: 3,
      );

      expect(window.caps, [15]);
    });

    test('is empty when no future non-rest day remains', () {
      final plan = _plan(dailyPlans: [
        _day(DateTime(2026, 3, 9)),
        _day(DateTime(2026, 3, 11), isRestDay: true),
      ]);

      final window = RedistributionWindow.compute(
        plan,
        today: today,
        strategy: 'days:3',
        absenceDays: 3,
      );

      expect(window.dayIndexes, isEmpty);
      expect(window.remainingDays, 0);
    });
  });

  group('RedistributionWindow.ranRecently', () {
    test('is true for a redistribution stamped today', () {
      final plan = _plan(
        dailyPlans: const [],
        metadata: {'lastRedistributionDate': today.toIso8601String()},
      );
      expect(RedistributionWindow.ranRecently(plan, today), isTrue);
    });

    test('is true for a redistribution stamped yesterday', () {
      final plan = _plan(
        dailyPlans: const [],
        metadata: {
          'lastRedistributionDate':
              DateTime(2026, 3, 9, 18, 0).toIso8601String(),
        },
      );
      expect(RedistributionWindow.ranRecently(plan, today), isTrue);
    });

    test('is false for a redistribution stamped two days ago', () {
      final plan = _plan(
        dailyPlans: const [],
        metadata: {
          'lastRedistributionDate':
              DateTime(2026, 3, 8, 0, 0).toIso8601String(),
        },
      );
      expect(RedistributionWindow.ranRecently(plan, today), isFalse);
    });

    test('compares calendar days, not 24h spans (DST-safe, #2855)', () {
      // Spring-forward day (US): today is 2026-03-09 and the stamp is
      // 2026-03-08 midnight. A Duration-based check subtracts 24h from
      // 08:00 and lands on 2026-03-08 08:00, so the stamp looks "older" and
      // the redistribution wrongly re-runs. Calendar-day comparison skips.
      final todayAfterDst = DateTime(2026, 3, 9, 8);
      final plan = _plan(
        dailyPlans: const [],
        metadata: {
          'lastRedistributionDate':
              DateTime(2026, 3, 8, 0, 0).toIso8601String(),
        },
      );
      expect(RedistributionWindow.ranRecently(plan, todayAfterDst), isTrue);
    });
  });

  group('RedistributionWindow.appliedExtraMinutesForCurrentAbsence', () {
    Map<String, dynamic> freshMetadata() => {
          'lastRedistributionDate': today.toIso8601String(),
          'lastRedistributionBaseTargets': {
            DateTime(2026, 3, 11).toIso8601String(): 60,
            DateTime(2026, 3, 12).toIso8601String(): 40,
          },
        };

    test('sums the actual dailyPlans target increases', () {
      final plan = _plan(
        dailyPlans: [
          _day(DateTime(2026, 3, 11), targetMinutes: 65), // +5
          _day(DateTime(2026, 3, 12), targetMinutes: 45), // +5
        ],
        metadata: freshMetadata(),
      );

      expect(
        RedistributionWindow.appliedExtraMinutesForCurrentAbsence(
          plan,
          today: today,
          absenceDays: 3,
        ),
        10,
      );
    });

    test('a stale lastRedistributionDate with a new gap reports nothing', () {
      final plan = _plan(
        dailyPlans: [
          _day(DateTime(2026, 3, 11), targetMinutes: 65),
        ],
        metadata: {
          // A month-old redistribution...
          'lastRedistributionDate':
              DateTime(2026, 2, 1).toIso8601String(),
          'lastRedistributionBaseTargets': {
            DateTime(2026, 3, 11).toIso8601String(): 60,
          },
        },
      );

      // ...must not be claimed for a fresh 3-day absence.
      expect(
        RedistributionWindow.appliedExtraMinutesForCurrentAbsence(
          plan,
          today: today,
          absenceDays: 3,
        ),
        isNull,
      );
    });

    test('a fresh stamp inside the absence window is reported', () {
      final plan = _plan(
        dailyPlans: [
          _day(DateTime(2026, 3, 11), targetMinutes: 70),
        ],
        metadata: {
          'lastRedistributionDate':
              DateTime(2026, 3, 8).toIso8601String(),
          'lastRedistributionBaseTargets': {
            DateTime(2026, 3, 11).toIso8601String(): 60,
          },
        },
      );

      expect(
        RedistributionWindow.appliedExtraMinutesForCurrentAbsence(
          plan,
          today: today,
          absenceDays: 5,
        ),
        10,
      );
    });

    test('no recorded baseline means nothing is claimed', () {
      final plan = _plan(
        dailyPlans: [
          _day(DateTime(2026, 3, 11), targetMinutes: 65),
        ],
        metadata: {'lastRedistributionDate': today.toIso8601String()},
      );

      expect(
        RedistributionWindow.appliedExtraMinutesForCurrentAbsence(
          plan,
          today: today,
          absenceDays: 3,
        ),
        isNull,
      );
    });

    test('never reports negative deltas when a day target was lowered', () {
      final plan = _plan(
        dailyPlans: [
          _day(DateTime(2026, 3, 11), targetMinutes: 50), // -10
          _day(DateTime(2026, 3, 12), targetMinutes: 45), // +5
        ],
        metadata: freshMetadata(),
      );

      expect(
        RedistributionWindow.appliedExtraMinutesForCurrentAbsence(
          plan,
          today: today,
          absenceDays: 3,
        ),
        5,
      );
    });
  });
}
