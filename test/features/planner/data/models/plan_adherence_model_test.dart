import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

void main() {
  group('PlanAdherenceModel', () {
    final date = DateTime(2026, 5, 16);
    const id = 'adherence-1';
    const studentId = 'student-1';
    const planId = 'plan-1';

    group('constructor', () {
      test('creates instance with required fields', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
        );
        expect(model.id, id);
        expect(model.studentId, studentId);
        expect(model.date, date);
        expect(model.plannedQuestions, 0);
        expect(model.actualQuestions, 0);
        expect(model.plannedMinutes, 0);
        expect(model.actualMinutes, 0);
        expect(model.adherenceScore, 0.0);
        expect(model.planId, isNull);
        expect(model.metadata, isNull);
      });

      test('accepts all optional fields', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
          plannedQuestions: 20, actualQuestions: 15,
          plannedMinutes: 60, actualMinutes: 45,
          adherenceScore: 0.75, planId: planId,
          metadata: {'source': 'manual'},
        );
        expect(model.plannedQuestions, 20);
        expect(model.actualQuestions, 15);
        expect(model.plannedMinutes, 60);
        expect(model.actualMinutes, 45);
        expect(model.adherenceScore, 0.75);
        expect(model.planId, planId);
        expect(model.metadata, {'source': 'manual'});
      });
    });

    group('copyWith', () {
      test('returns identical copy with no args', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
        );
        final copy = model.copyWith();
        expect(copy.id, model.id);
        expect(copy.studentId, model.studentId);
        expect(copy.date, model.date);
      });

      test('updates specified fields', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
        );
        final later = DateTime(2026, 5, 17);
        final copy = model.copyWith(
          date: later, actualQuestions: 10, adherenceScore: 0.5,
        );
        expect(copy.date, later);
        expect(copy.actualQuestions, 10);
        expect(copy.adherenceScore, 0.5);
        expect(copy.id, id);
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
          plannedQuestions: 20, actualQuestions: 15,
          plannedMinutes: 60, actualMinutes: 45,
          adherenceScore: 0.75, planId: planId,
          metadata: {'source': 'manual'},
        );
        final json = model.toJson();
        expect(json['id'], id);
        expect(json['studentId'], studentId);
        expect(json['date'], date.toUtc().toIso8601String());
        expect(json['plannedQuestions'], 20);
        expect(json['actualQuestions'], 15);
        expect(json['plannedMinutes'], 60);
        expect(json['actualMinutes'], 45);
        expect(json['adherenceScore'], 0.75);
        expect(json['planId'], planId);
        expect(json['metadata'], {'source': 'manual'});
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'id': id,
          'studentId': studentId,
          'date': date.toIso8601String(),
          'plannedQuestions': 20,
          'actualQuestions': 15,
          'plannedMinutes': 60,
          'actualMinutes': 45,
          'adherenceScore': 0.75,
          'planId': planId,
          'metadata': {'source': 'manual'},
        };
        final model = PlanAdherenceModel.fromJson(json);
        expect(model.id, id);
        expect(model.studentId, studentId);
        expect(model.date, date);
        expect(model.plannedQuestions, 20);
        expect(model.actualQuestions, 15);
        expect(model.plannedMinutes, 60);
        expect(model.actualMinutes, 45);
        expect(model.adherenceScore, 0.75);
        expect(model.planId, planId);
        expect(model.metadata, {'source': 'manual'});
      });

      test('handles missing optional fields', () {
        final json = {
          'id': id,
          'studentId': studentId,
          'date': date.toIso8601String(),
        };
        final model = PlanAdherenceModel.fromJson(json);
        expect(model.plannedQuestions, 0);
        expect(model.adherenceScore, 0.0);
        expect(model.planId, isNull);
        expect(model.metadata, isNull);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = PlanAdherenceModel(
          id: 'rt-1', studentId: studentId, date: date,
          plannedQuestions: 20, actualQuestions: 15,
          plannedMinutes: 60, actualMinutes: 45,
          adherenceScore: 0.75, planId: planId,
          metadata: {'source': 'auto', 'version': 2},
        );
        final restored = PlanAdherenceModel.fromJson(original.toJson());
        expect(restored.id, original.id);
        expect(restored.studentId, original.studentId);
        // toJson serializes UTC, so compare instants, not zones.
        expect(restored.date.millisecondsSinceEpoch,
            original.date.millisecondsSinceEpoch);
        expect(restored.plannedQuestions, original.plannedQuestions);
        expect(restored.actualQuestions, original.actualQuestions);
        expect(restored.plannedMinutes, original.plannedMinutes);
        expect(restored.actualMinutes, original.actualMinutes);
        expect(restored.adherenceScore, original.adherenceScore);
        expect(restored.planId, original.planId);
        expect(restored.metadata, original.metadata);
      });

      test('round-trip with null optionals', () {
        final original = PlanAdherenceModel(
          id: 'rt-2', studentId: studentId, date: date,
        );
        final restored = PlanAdherenceModel.fromJson(original.toJson());
        expect(restored.planId, isNull);
        expect(restored.metadata, isNull);
        expect(restored.plannedQuestions, 0);
        expect(restored.adherenceScore, 0.0);
      });
    });

    group('reported dimensions', () {
      test('legacy rows without a stored set report both dimensions', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
        );
        expect(model.reportedDimensions, isNull);
        expect(model.reportsQuestions, isTrue);
        expect(model.reportsMinutes, isTrue);
        expect(model.effectiveReportedDimensions,
            AdherenceDimension.values.toSet());
      });

      test('a stored set limits the reported dimensions', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
          reportedDimensions: {AdherenceDimension.minutes},
        );
        expect(model.reportsQuestions, isFalse);
        expect(model.reportsMinutes, isTrue);
      });

      test('serializes and restores the set', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
          reportedDimensions: {AdherenceDimension.questions},
        );
        final json = model.toJson();
        expect(json['reportedDimensions'], ['questions']);
        expect(
          PlanAdherenceModel.fromJson(json).reportedDimensions,
          {AdherenceDimension.questions},
        );
      });

      test('fromJson ignores unknown dimension names', () {
        final model = PlanAdherenceModel.fromJson({
          'id': id,
          'studentId': studentId,
          'date': date.toIso8601String(),
          'reportedDimensions': ['minutes', 'futureDimension'],
        });
        expect(model.reportedDimensions, {AdherenceDimension.minutes});
      });

      test('copyWith can change the set', () {
        final model = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
          reportedDimensions: {AdherenceDimension.minutes},
        );
        final copy = model.copyWith(
          reportedDimensions: {AdherenceDimension.questions},
        );
        expect(copy.reportedDimensions, {AdherenceDimension.questions});
      });
    });

    group('countsForAdherenceStats', () {
      test('counts a record with planned work', () {
        final model = PlanAdherenceModel(
          id: 'count-1', studentId: studentId, date: date,
          plannedQuestions: 10, plannedMinutes: 60, adherenceScore: 0.5,
        );
        expect(model.countsForAdherenceStats, isTrue);
      });

      test('excludes an explicitly off-plan record', () {
        final model = PlanAdherenceModel(
          id: 'count-2', studentId: studentId, date: date,
          plannedQuestions: 10, plannedMinutes: 60, isOffPlan: true,
        );
        expect(model.countsForAdherenceStats, isFalse);
      });

      test('excludes a legacy 0/0 row that predates the off-plan field', () {
        // Rows written before isOffPlan existed deserialize as false, and
        // the old scorer rated their 0/0-planned days 1.0 (#2629). They
        // carry no adherence even though the flag is unset.
        final model = PlanAdherenceModel(
          id: 'count-3', studentId: studentId, date: date,
          actualQuestions: 4, actualMinutes: 30, adherenceScore: 1.0,
        );
        expect(model.countsForAdherenceStats, isFalse);
      });

      test('keeps a 0/0 row that carries a real low score', () {
        // Day-collapsing and agreement fixtures rely on these being
        // evaluated days (#1338/#351): only the perfect-day artifact goes.
        final model = PlanAdherenceModel(
          id: 'count-4', studentId: studentId, date: date,
          actualQuestions: 2, actualMinutes: 10, adherenceScore: 0.3,
        );
        expect(model.countsForAdherenceStats, isTrue);
      });

      test('legacy json without isOffPlan stays uncounted for 0/0 rows', () {
        final model = PlanAdherenceModel.fromJson({
          'id': 'count-5',
          'studentId': studentId,
          'date': date.toIso8601String(),
          'adherenceScore': 1.0,
        });
        expect(model.isOffPlan, isFalse);
        expect(model.countsForAdherenceStats, isFalse);
      });
    });

    group('equality', () {
      test('identical instances are equal', () {
        final a = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
        );
        expect(a == a, isTrue);
      });

      test('different instances are not equal', () {
        final a = PlanAdherenceModel(
          id: id, studentId: studentId, date: date,
        );
        final b = PlanAdherenceModel(
          id: 'other', studentId: studentId, date: date,
        );
        expect(a == b, isFalse);
      });

    });
  });
}
