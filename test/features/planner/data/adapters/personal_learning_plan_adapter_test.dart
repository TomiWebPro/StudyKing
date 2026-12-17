import 'package:flutter_test/flutter_test.dart';
import 'package:hive/src/adapters/date_time_adapter.dart';
import 'package:hive/src/binary/binary_reader_impl.dart';
import 'package:hive/src/binary/binary_writer_impl.dart';
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:studyking/features/planner/data/adapters/personal_learning_plan_adapter.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import '../../../../helpers/hive_test_utils.dart';

TypeRegistryImpl _registry() {
  return TypeRegistryImpl()
    ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
    ..registerAdapter(PersonalLearningPlanAdapter())
    ..registerAdapter(DailyPlanAdapter())
    ..registerAdapter(PlannedTopicAdapter())
    ..registerAdapter(PlanSummaryAdapter())
    ..registerAdapter(PlanRecommendationAdapter());
}


TestBinaryReader _frameReader(Map<int, dynamic> fields) {
  final cache = <int, dynamic>{0: fields.length};
  var position = 1;
  fields.forEach((key, value) {
    cache[position++] = key;
    cache[position++] = value;
  });
  return TestBinaryReader(cache);
}

void main() {
  group('PersonalLearningPlanAdapter', () {
    test('typeId is 19', () {
      expect(PersonalLearningPlanAdapter().typeId, 19);
    });

    test('hashCode and equality', () {
      expect(PersonalLearningPlanAdapter().hashCode, PersonalLearningPlanAdapter().hashCode);
      expect(PersonalLearningPlanAdapter() == PersonalLearningPlanAdapter(), isTrue);
    });

    test('write/read round-trip', () {
      final registry = _registry();
      final adapter = PersonalLearningPlanAdapter();
      final now = DateTime.now();
      final source = PersonalLearningPlan(
        studentId: 's1',
        generatedAt: now,
        dailyPlans: [
          DailyPlan(
            date: now, dayNumber: 1,
            priorityTopics: [
              PlannedTopic(
                topicId: 't1', topicTitle: 'Algebra', priority: 1.0,
                reason: 'Weak', readinessScore: 0.5, reviewUrgency: 0.8,
                estimatedQuestions: 10, estimatedMinutes: 30, reasons: ['weak'],
              ),
            ],
            reviewQuestionIds: ['q1'], stretchGoalQuestionIds: [],
            targetQuestions: 10, targetMinutes: 30, focus: 'Algebra',
            isRestDay: false,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 10, totalMinutes: 30, newTopics: 1, reviewTopics: 2,
          estimatedCoverage: 0.5, focusAreas: ['Algebra'],
        ),
        recommendations: [
          PlanRecommendation(
            topicId: 't2', reason: 'Prerequisite', recommendationType: 'study',
            priority: 0.9, explanations: ['Needs improvement'],
          ),
        ],
        planDurationDays: 30,
        targetMinutesPerDay: 45.0,
        targetQuestionsPerDay: 20,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.studentId, 's1');
      expect(restored.dailyPlans.length, 1);
      expect(restored.dailyPlans[0].dayNumber, 1);
      expect(restored.dailyPlans[0].priorityTopics.length, 1);
      expect(restored.summary.totalQuestions, 10);
      expect(restored.recommendations.length, 1);
      expect(restored.planDurationDays, 30);
      expect(restored.targetMinutesPerDay, 45.0);
    });

    test('write/read with minimal fields', () {
      final registry = _registry();
      final adapter = PersonalLearningPlanAdapter();
      final now = DateTime.now();
      final source = PersonalLearningPlan(
        studentId: 's1', generatedAt: now,
        dailyPlans: [],
        summary: PlanSummary(totalQuestions: 0, totalMinutes: 0, newTopics: 0, reviewTopics: 0, estimatedCoverage: 0.0, focusAreas: []),
        recommendations: [],
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.planDurationDays, 7);
      expect(restored.targetMinutesPerDay, 30.0);
      expect(restored.targetQuestionsPerDay, 15);
    });
  });

  group('DailyPlanAdapter', () {
    test('typeId is 20', () {
      expect(DailyPlanAdapter().typeId, 20);
    });

    test('write/read round-trip', () {
      final registry = _registry();
      final adapter = DailyPlanAdapter();
      final now = DateTime.now();
      final source = DailyPlan(
        date: now, dayNumber: 2, priorityTopics: [],
        reviewQuestionIds: ['q1'], stretchGoalQuestionIds: [],
        targetQuestions: 15, targetMinutes: 45, focus: 'Review',
        isRestDay: false,
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.dayNumber, 2);
      expect(restored.targetQuestions, 15);
      expect(restored.isRestDay, isFalse);
    });
  });

  group('PlannedTopicAdapter', () {
    test('typeId is 21', () {
      expect(PlannedTopicAdapter().typeId, 21);
    });

    test('write/read round-trip', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(PlannedTopicAdapter());
      final adapter = PlannedTopicAdapter();
      final source = PlannedTopic(
        topicId: 't1', topicTitle: 'Algebra', priority: 0.8,
        reason: 'Weak', readinessScore: 0.4, reviewUrgency: 0.9,
        estimatedQuestions: 5, estimatedMinutes: 15, reasons: ['low score'],
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.topicId, 't1');
      expect(restored.priority, 0.8);
      expect(restored.estimatedQuestions, 5);
      expect(restored.reasons, ['low score']);
    });
  });

  group('PlanSummaryAdapter', () {
    test('typeId is 22', () {
      expect(PlanSummaryAdapter().typeId, 22);
    });

    test('write/read round-trip', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(PlanSummaryAdapter());
      final adapter = PlanSummaryAdapter();
      final source = PlanSummary(
        totalQuestions: 50, totalMinutes: 120, newTopics: 3, reviewTopics: 0,
        estimatedCoverage: 0.6, focusAreas: ['Math'],
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.totalQuestions, 50);
      expect(restored.totalMinutes, 120);
      expect(restored.estimatedCoverage, 0.6);
      expect(restored.focusAreas, ['Math']);
    });
  });

  group('PlanRecommendationAdapter', () {
    test('typeId is 23', () {
      expect(PlanRecommendationAdapter().typeId, 23);
    });

    test('write/read round-trip', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(PlanRecommendationAdapter());
      final adapter = PlanRecommendationAdapter();
      final source = PlanRecommendation(
        topicId: 't1', reason: 'Prerequisite', recommendationType: 'study',
        priority: 0.95, explanations: ['Must learn first'],
        prerequisiteReason: 'Required for calculus',
        weaknessReason: 'Score low',
        reviewReason: 'Overdue',
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.topicId, 't1');
      expect(restored.recommendationType, 'study');
      expect(restored.priority, 0.95);
      expect(restored.explanations, ['Must learn first']);
      expect(restored.prerequisiteReason, 'Required for calculus');
    });
  });

  group('malformed frames (#2820, #2821)', () {
    test('PersonalLearningPlan mixed lists filtered; non-map metadata -> null', () {
      final now = DateTime(2026, 1, 1);
      final dailyPlan = DailyPlan(
        date: now,
        dayNumber: 1,
        priorityTopics: const [],
        reviewQuestionIds: const [],
        stretchGoalQuestionIds: const [],
        targetQuestions: 10,
        targetMinutes: 30,
      );
      final summary = PlanSummary(
        totalQuestions: 10,
        totalMinutes: 30,
        newTopics: 1,
        reviewTopics: 0,
        estimatedCoverage: 0.5,
        focusAreas: const [],
      );
      final recommendation = PlanRecommendation(
        topicId: 't1',
        reason: 'Weak',
        recommendationType: 'study',
        priority: 1.0,
        explanations: const [],
      );
      final restored = PersonalLearningPlanAdapter().read(_frameReader({
        0: 's1',
        1: now,
        2: [dailyPlan, 'bad'],
        3: summary,
        4: [recommendation, 42],
        8: 'corrupt-string',
      }));
      expect(restored.dailyPlans.single.dayNumber, 1);
      expect(restored.recommendations.single.topicId, 't1');
      expect(restored.metadata, isNull);
    });

    test('DailyPlan mixed lists are filtered at read', () {
      final now = DateTime(2026, 1, 1);
      final topic = PlannedTopic(
        topicId: 't1',
        topicTitle: 'Algebra',
        priority: 1.0,
        reason: 'Weak',
        readinessScore: 0.5,
        reviewUrgency: 0.8,
        estimatedQuestions: 10,
        estimatedMinutes: 30,
        reasons: const [],
      );
      final restored = DailyPlanAdapter().read(_frameReader({
        0: now,
        1: 1,
        2: [topic, 'bad'],
        3: ['q1', 2, 'q2'],
        4: ['s1'],
        5: 10,
        6: 30,
      }));
      expect(restored.priorityTopics.single.topicId, 't1');
      expect(restored.reviewQuestionIds, ['q1', 'q2']);
      expect(restored.stretchGoalQuestionIds, ['s1']);
    });

    test('PlannedTopic mixed reasons are filtered at read', () {
      final restored = PlannedTopicAdapter().read(_frameReader({
        0: 't1',
        1: 'Algebra',
        2: 1.0,
        3: 'Weak',
        4: 0.5,
        5: 0.8,
        6: 10,
        7: 30,
        8: ['r1', 3, 'r2'],
      }));
      expect(restored.reasons, ['r1', 'r2']);
    });

    test('PlanSummary mixed focusAreas filtered; non-map workload -> null', () {
      final restored = PlanSummaryAdapter().read(_frameReader({
        0: 10,
        1: 30,
        4: 0.5,
        5: ['algebra', 1],
        6: 123,
      }));
      expect(restored.focusAreas, ['algebra']);
      expect(restored.workloadDistribution, isNull);
    });

    test('PlanRecommendation mixed explanations are filtered at read', () {
      final restored = PlanRecommendationAdapter().read(_frameReader({
        0: 't1',
        1: 'Weak',
        2: 'study',
        3: 1.0,
        4: ['e1', 9, 'e2'],
      }));
      expect(restored.explanations, ['e1', 'e2']);
    });
  });
}
