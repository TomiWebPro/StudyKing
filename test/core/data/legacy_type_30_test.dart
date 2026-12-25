import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/legacy_type_30.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_metric_model.dart';

/// Hand-written stand-in proving [LegacyType30] is a marker interface:
/// an arbitrary class can implement it without providing any members.
class _FakeLegacyType30 implements LegacyType30 {
  const _FakeLegacyType30(this.label);

  final String label;
}

PlanAdherenceMetric _metric() => PlanAdherenceMetric(
  date: DateTime.utc(2026, 12, 15),
  studentId: 'student-1',
  plannedQuestions: 10,
  actualQuestions: 8,
  plannedMinutes: 60,
  actualMinutes: 45,
  adherenceScore: 0.8,
);

void main() {
  group('LegacyType30', () {
    test('real metric model is a LegacyType30 through the interface', () {
      final metric = _metric();

      final LegacyType30 legacy = metric;

      expect(legacy, isA<LegacyType30>());
      expect(legacy, isA<PlanAdherenceMetric>());
      // Assigning through the marker interface preserves identity, which is
      // what the type-30 Hive adapter relies on when it casts values back.
      expect(identical(legacy, metric), isTrue);
      expect((legacy as PlanAdherenceMetric).studentId, 'student-1');
    });

    test('metric survives a round-trip through a LegacyType30 collection', () {
      final metric = _metric();
      final values = <LegacyType30>[_metric(), const _FakeLegacyType30('x')];

      expect(values.whereType<PlanAdherenceMetric>(), hasLength(1));
      expect(values.whereType<_FakeLegacyType30>().single.label, 'x');
      expect(values, contains(metric));
    });

    test('marker interface can be implemented by a standalone class', () {
      const fake = _FakeLegacyType30('stand-in');

      const LegacyType30 legacy = fake;

      expect(legacy, isA<_FakeLegacyType30>());
      expect((legacy as _FakeLegacyType30).label, 'stand-in');
      expect(fake == const _FakeLegacyType30('stand-in'), isTrue);
    });
  });
}
