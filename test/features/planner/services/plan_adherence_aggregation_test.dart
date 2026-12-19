import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/services/plan_adherence_aggregation.dart';

PlanAdherenceModel _record(DateTime date, double score) => PlanAdherenceModel(
  id: 'r-${date.toIso8601String()}-$score',
  studentId: 'student1',
  date: date,
  adherenceScore: score,
);

void main() {
  group('meanAdherenceByDay', () {
    test('averages several records on the same calendar day', () {
      final scores = meanAdherenceByDay([
        _record(DateTime(2026, 1, 5, 9), 1.0),
        _record(DateTime(2026, 1, 5, 18), 0.2),
        _record(DateTime(2026, 1, 5, 22), 0.6),
      ]);

      expect(scores, hasLength(1));
      expect(scores[DateTime(2026, 1, 5)], closeTo(0.6, 1e-9));
    });

    test('keeps one entry per day and ignores the time of day', () {
      final scores = meanAdherenceByDay([
        _record(DateTime(2026, 1, 5, 8), 0.4),
        _record(DateTime(2026, 1, 5, 20), 0.4),
        _record(DateTime(2026, 1, 6, 7), 0.9),
      ]);

      expect(scores.keys.toSet(), {DateTime(2026, 1, 5), DateTime(2026, 1, 6)});
      expect(scores[DateTime(2026, 1, 5)], closeTo(0.4, 1e-9));
      expect(scores[DateTime(2026, 1, 6)], closeTo(0.9, 1e-9));
    });

    test('a single record keeps its score', () {
      final scores = meanAdherenceByDay([_record(DateTime(2026, 2, 3), 0.75)]);
      expect(scores[DateTime(2026, 2, 3)], closeTo(0.75, 1e-9));
    });

    test('is empty for no records', () {
      expect(meanAdherenceByDay(const []), isEmpty);
    });

    test('one good record cannot mask several bad ones on the same day', () {
      final scores = meanAdherenceByDay([
        _record(DateTime(2026, 1, 5, 9), 1.0),
        _record(DateTime(2026, 1, 5, 10), 0.0),
        _record(DateTime(2026, 1, 5, 11), 0.0),
      ]);
      expect(isCompletedPlanDay(scores[DateTime(2026, 1, 5)]), isFalse);
    });
  });

  group('isCompletedPlanDay', () {
    test('completes at the low-adherence threshold and above', () {
      expect(isCompletedPlanDay(0.5), isTrue);
      expect(isCompletedPlanDay(0.5001), isTrue);
      expect(isCompletedPlanDay(1.0), isTrue);
    });

    test('does not complete below the threshold or without a score', () {
      expect(isCompletedPlanDay(0.4999), isFalse);
      expect(isCompletedPlanDay(0.0), isFalse);
      expect(isCompletedPlanDay(null), isFalse);
    });
  });
}
