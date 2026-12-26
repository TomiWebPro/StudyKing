import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/missed_minutes_calculator.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

PlanAdherenceModel _record(
  DateTime date, {
  int plannedMinutes = 0,
  int actualMinutes = 0,
  double score = 0.5,
}) =>
    PlanAdherenceModel(
      id: 'r-${date.toIso8601String()}-$plannedMinutes-$actualMinutes',
      studentId: 'test-student',
      date: date,
      plannedMinutes: plannedMinutes,
      actualMinutes: actualMinutes,
      adherenceScore: score,
    );

void main() {
  group('MissedMinutesCalculator.collapse', () {
    test('sums actuals, keeps the max planned and the mean score per day', () {
      final day = DateTime(2026, 5, 9);
      final inputs = MissedMinutesCalculator.collapse([
        _record(day, plannedMinutes: 40, actualMinutes: 10, score: 0.2),
        _record(day, plannedMinutes: 60, actualMinutes: 5, score: 0.4),
        _record(day.add(const Duration(days: 1)), plannedMinutes: 30,
            actualMinutes: 30, score: 1.0),
      ]);

      // Planned is a day target stored per row: max, never the 100 sum.
      expect(inputs.plannedByDay[day], 60);
      expect(inputs.actualByDay[day], 15);
      expect(inputs.dayScores[day], closeTo(0.3, 1e-9));
      expect(inputs.actualByDay[day.add(const Duration(days: 1))], 30);
    });
  });

  group('MissedMinutesCalculator.sum', () {
    final day1 = DateTime(2026, 5, 8);
    final day2 = DateTime(2026, 5, 9);

    test('sums max(0, planned - actual) only over the given window', () {
      final inputs = MissedMinutesCalculator.collapse([
        _record(day1, plannedMinutes: 60, actualMinutes: 20),
        _record(day2, plannedMinutes: 90, actualMinutes: 120),
      ]);

      // day2 over-achieved: no negative shortfall.
      final result = MissedMinutesCalculator.sum([day1, day2], inputs: inputs);
      expect(result.isSuccess, isTrue);
      expect(result.data, 40);

      // The window is the caller's parameter: a one-day window only counts it.
      expect(
        MissedMinutesCalculator.sum([day2], inputs: inputs).data,
        0,
      );
    });

    test('prefers recorded planned minutes over the plan target', () {
      final inputs = MissedMinutesCalculator.collapse([
        _record(day1, plannedMinutes: 45, actualMinutes: 5),
      ]);

      final result = MissedMinutesCalculator.sum(
        [day1],
        inputs: inputs,
        planTargetByDay: {day1: 60},
      );
      expect(result.data, 40); // 45 - 5, not 60 - 5
    });

    test('falls back to the score against the global target only when the '
        'day has no planned data at all', () {
      final inputs = MissedMinutesCalculator.collapse([
        _record(day1, plannedMinutes: 0, actualMinutes: 0, score: 0.25),
      ]);

      final withFallback = MissedMinutesCalculator.sum(
        [day1],
        inputs: inputs,
        fallbackTargetMinutesPerDay: 100,
      );
      expect(withFallback.data, 75);

      // Without a fallback target the day contributes nothing: the global
      // target alone is never treated as the missed amount.
      final noFallback =
          MissedMinutesCalculator.sum([day1], inputs: inputs);
      expect(noFallback.data, 0);

      // A known plan target wins over the score fallback.
      final withTarget = MissedMinutesCalculator.sum(
        [day1],
        inputs: inputs,
        planTargetByDay: {day1: 40},
        fallbackTargetMinutesPerDay: 100,
      );
      expect(withTarget.data, 40);
    });
  });
}
