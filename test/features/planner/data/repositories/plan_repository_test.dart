import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/adapters/personal_learning_plan_adapter.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';

PersonalLearningPlan createPlan({
  String studentId = 'student-1',
  int planDurationDays = 7,
  String? planId,
}) {
  final now = DateTime(2025, 1, 15);
  return PersonalLearningPlan(
    studentId: studentId,
    planId: planId,
    generatedAt: now,
    dailyPlans: [
      DailyPlan(
        date: now,
        dayNumber: 1,
        priorityTopics: [
          PlannedTopic(
            topicId: 't1', topicTitle: 'Algebra',
            priority: 0.9, reason: 'Weak area',
            readinessScore: 0.3, reviewUrgency: 0.8,
            estimatedQuestions: 10, estimatedMinutes: 30,
            reasons: ['needs practice'],
          ),
        ],
        reviewQuestionIds: ['q1', 'q2'],
        stretchGoalQuestionIds: ['q3'],
        targetQuestions: 10,
        targetMinutes: 30,
      ),
    ],
    summary: PlanSummary(
      totalQuestions: 10,
      totalMinutes: 30,
      newTopics: 2,
      reviewTopics: 3,
      estimatedCoverage: 0.75,
      focusAreas: ['algebra'],
    ),
    recommendations: [
      PlanRecommendation(
        topicId: 't1', reason: 'Weak', recommendationType: 'practice',
        priority: 0.9, explanations: ['needs work'],
      ),
    ],
    planDurationDays: planDurationDays,
  );
}

void main() {
  group('error handling', () {
    test('create returns failure when box throws', () async {
      final repo = PlanRepository();
      repo.attachBox(_ThrowingPlanBox());
      final plan = createPlan();
      final result = await repo.create(plan);
      expect(result.isFailure, isTrue);
    });

    test('savePlan returns failure when box throws', () async {
      final repo = PlanRepository();
      repo.attachBox(_ThrowingPlanBox());
      final plan = createPlan();
      final result = await repo.savePlan(plan);
      expect(result.isFailure, isTrue);
    });

    test('loadPlan returns failure when box throws', () async {
      final repo = PlanRepository();
      repo.attachBox(_ThrowingPlanBox());
      final result = await repo.loadPlan('any');
      expect(result.isFailure, isTrue);
    });

    test('deletePlan returns failure when box throws', () async {
      final repo = PlanRepository();
      repo.attachBox(_ThrowingPlanBox());
      final result = await repo.deletePlan('any');
      expect(result.isFailure, isTrue);
    });

    test('hasPlan returns failure when box throws', () async {
      final repo = PlanRepository();
      repo.attachBox(_ThrowingPlanBox());
      final result = await repo.hasPlan('any');
      expect(result.isFailure, isTrue);
    });

    test('getAllPlans returns failure when box throws', () async {
      final repo = PlanRepository();
      repo.attachBox(_ThrowingPlanBox());
      final result = await repo.getAllPlans();
      expect(result.isFailure, isTrue);
    });
  });

  group('PlanRepository with real Hive', () {
    late String hivePath;
    late PlanRepository repository;

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('plan_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      if (!Hive.isAdapterRegistered(19)) {
        Hive.registerAdapter(PersonalLearningPlanAdapter());
      }
      if (!Hive.isAdapterRegistered(20)) {
        Hive.registerAdapter(DailyPlanAdapter());
      }
      if (!Hive.isAdapterRegistered(21)) {
        Hive.registerAdapter(PlannedTopicAdapter());
      }
      if (!Hive.isAdapterRegistered(22)) {
        Hive.registerAdapter(PlanSummaryAdapter());
      }
      if (!Hive.isAdapterRegistered(23)) {
        Hive.registerAdapter(PlanRecommendationAdapter());
      }
      repository = PlanRepository();
      await repository.init();
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    test('init opens the box and readies the repository', () {
      expect(repository, isNotNull);
    });

    group('savePlan', () {
      test('stores a plan', () async {
        final plan = createPlan();
        await repository.savePlan(plan);
        final stored = await repository.loadPlan('student-1');
        expect(stored.data, isNotNull);
        expect(stored.data!.studentId, 'student-1');
      });

      test('stores a plan retrievable by studentId', () async {
        final plan = createPlan(studentId: 'custom-student');
        await repository.savePlan(plan);
        final stored = await repository.loadPlan('custom-student');
        expect(stored.data, isNotNull);
      });

      test('overwrites existing plan for same student', () async {
        final plan1 = createPlan(planDurationDays: 7);
        final plan2 = createPlan(planDurationDays: 14);
        await repository.savePlan(plan1);
        await repository.savePlan(plan2);
        final stored = await repository.loadPlan('student-1');
        expect(stored.data?.planDurationDays, 14);
      });

      test('preserves all fields', () async {
        final plan = createPlan();
        await repository.savePlan(plan);
        final stored = await repository.loadPlan('student-1');
        expect(stored.data!.generatedAt, plan.generatedAt);
        expect(stored.data!.summary.totalQuestions, 10);
        expect(stored.data!.recommendations.length, 1);
        expect(stored.data!.dailyPlans.length, 1);
        expect(stored.data!.dailyPlans[0].dayNumber, 1);
      });
    });

    group('loadPlan', () {
      test('returns null for non-existent student', () async {
        expect((await repository.loadPlan('nonexistent')).data, isNull);
      });

      test('returns stored plan', () async {
        final plan = createPlan();
        await repository.savePlan(plan);
        final stored = await repository.loadPlan('student-1');
        expect(stored.data, isNotNull);
        expect(stored.data!.studentId, 'student-1');
      });

      test('returns different plans for different students', () async {
        await repository.savePlan(createPlan(studentId: 's1', planDurationDays: 7));
        await repository.savePlan(createPlan(studentId: 's2', planDurationDays: 14));
        final s1 = await repository.loadPlan('s1');
        final s2 = await repository.loadPlan('s2');
        expect(s1.data!.planDurationDays, 7);
        expect(s2.data!.planDurationDays, 14);
      });
    });

    group('deletePlan', () {
      test('removes a plan', () async {
        await repository.savePlan(createPlan());
        await repository.deletePlan('student-1');
        expect((await repository.loadPlan('student-1')).data, isNull);
      });

      test('does not affect other students', () async {
        await repository.savePlan(createPlan(studentId: 's1'));
        await repository.savePlan(createPlan(studentId: 's2'));
        await repository.deletePlan('s1');
        expect((await repository.loadPlan('s1')).data, isNull);
        expect((await repository.loadPlan('s2')).data, isNotNull);
      });

      test('does nothing for non-existent plan', () async {
        await repository.deletePlan('nonexistent');
      });
    });

    group('hasPlan', () {
      test('returns false when no plan exists', () async {
        expect((await repository.hasPlan('student-1')).data, isFalse);
      });

      test('returns true when plan exists', () async {
        await repository.savePlan(createPlan());
        expect((await repository.hasPlan('student-1')).data, isTrue);
      });

      test('returns false after plan is deleted', () async {
        await repository.savePlan(createPlan());
        await repository.deletePlan('student-1');
        expect((await repository.hasPlan('student-1')).data, isFalse);
      });
    });

    group('re-keyed (UUID planId) plans (#2410)', () {
      const uuidPlanId = '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d';

      Future<PlanContextRepository> contextRepo() async {
        final ctx = PlanContextRepository();
        await ctx.init();
        return ctx;
      }

      test('loadPlan(studentId) returns the active re-keyed plan', () async {
        final plan = createPlan(planId: uuidPlanId, planDurationDays: 21);
        await repository.savePlan(plan);
        await (await contextRepo()).setActivePlanId('student-1', uuidPlanId);

        final stored = await repository.loadPlan('student-1');
        expect(stored.data, isNotNull);
        expect(stored.data!.planId, uuidPlanId);
        expect(stored.data!.planDurationDays, 21);
      });

      test('loadPlan(studentId) finds a re-keyed plan without an active pointer', () async {
        await repository.savePlan(createPlan(planId: uuidPlanId));

        final stored = await repository.loadPlan('student-1');
        expect(stored.data?.planId, uuidPlanId);
      });

      test('active re-keyed plan wins over a stale legacy entry', () async {
        await repository.savePlan(createPlan(planDurationDays: 7));
        await repository.savePlan(createPlan(planId: uuidPlanId, planDurationDays: 30));
        await (await contextRepo()).setActivePlanId('student-1', uuidPlanId);

        final stored = await repository.loadPlan('student-1');
        expect(stored.data?.planId, uuidPlanId);
        expect(stored.data?.planDurationDays, 30);
      });

      test('hasPlan and deletePlan work for a re-keyed plan', () async {
        await repository.savePlan(createPlan(planId: uuidPlanId));
        expect((await repository.hasPlan('student-1')).data, isTrue);

        await repository.deletePlan('student-1');

        expect((await repository.loadPlan('student-1')).data, isNull);
        expect((await repository.hasPlan('student-1')).data, isFalse);
        expect((await repository.getAllPlans()).data, isEmpty);
      });

      test('deletePlan(studentId) does not delete other students re-keyed plans', () async {
        await repository.savePlan(createPlan(studentId: 's1', planId: 'uuid-s1'));
        await repository.savePlan(createPlan(studentId: 's2', planId: 'uuid-s2'));
        await (await contextRepo()).setActivePlanId('s1', 'uuid-s1');

        await repository.deletePlan('s1');

        expect((await repository.loadPlan('s1')).data, isNull);
        expect((await repository.loadPlan('s2')).data?.planId, 'uuid-s2');
      });
    });

    group('plan resolution never guesses (#2410)', () {
      Future<PlanContextRepository> contextRepo() async {
        final ctx = PlanContextRepository();
        await ctx.init();
        return ctx;
      }

      test('loadPlan fails when the active plan pointer cannot be read', () async {
        final repo = PlanRepository(
          planContextRepository: _FailingPlanContextRepository(),
        );
        await repo.init();
        await repo.savePlan(createPlan(planId: 'uuid-1'));

        final result = await repo.loadPlan('student-1');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Plan context init failed'));
      });

      test('loadPlan fails when reading the active plan pointer fails', () async {
        final repo = PlanRepository(
          planContextRepository: _FailingActiveIdPlanContextRepository(),
        );
        await repo.init();
        await repo.savePlan(createPlan(planId: 'uuid-1'));

        final result = await repo.loadPlan('student-1');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Reading active plan id failed'));
      });

      test('hasPlan and deletePlan surface the pointer failure too', () async {
        final repo = PlanRepository(
          planContextRepository: _FailingPlanContextRepository(),
        );
        await repo.init();
        await repo.savePlan(createPlan(planId: 'uuid-1'));

        final has = await repo.hasPlan('student-1');
        final deleted = await repo.deletePlan('student-1');

        expect(has.isFailure, isTrue);
        expect(deleted.isFailure, isTrue);
        // Nothing was deleted on a failed resolution.
        expect((await repo.getAllPlans()).data, hasLength(1));
      });

      test('deletePlan completes when clearing the active pointer fails', () async {
        final repo = PlanRepository(
          planContextRepository: _FailingClearPlanContextRepository(),
        );
        await repo.init();
        await repo.savePlan(createPlan(planId: 'uuid-1'));

        final deleted = await repo.deletePlan('student-1');

        expect(deleted.isSuccess, isTrue);
        expect((await repo.getAllPlans()).data, isEmpty);
      });

      test('multiple matching plans without a pointer resolve to null, not the first', () async {
        await repository.savePlan(createPlan(planId: 'uuid-a', planDurationDays: 7));
        await repository.savePlan(createPlan(planId: 'uuid-b', planDurationDays: 14));

        final result = await repository.loadPlan('student-1');

        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
        expect((await repository.hasPlan('student-1')).data, isFalse);
      });

      test('an active pointer disambiguates multiple matching plans', () async {
        await repository.savePlan(createPlan(planId: 'uuid-a', planDurationDays: 7));
        await repository.savePlan(createPlan(planId: 'uuid-b', planDurationDays: 14));
        await (await contextRepo()).setActivePlanId('student-1', 'uuid-b');

        final result = await repository.loadPlan('student-1');

        expect(result.isSuccess, isTrue);
        expect(result.data?.planId, 'uuid-b');
      });

      test('a dangling active pointer falls back to the only stored plan', () async {
        await repository.savePlan(createPlan(planId: 'uuid-real'));
        await (await contextRepo()).setActivePlanId('student-1', 'uuid-gone');

        final result = await repository.loadPlan('student-1');

        expect(result.isSuccess, isTrue);
        expect(result.data?.planId, 'uuid-real');
      });
    });

    group('plan context maintenance (#2410)', () {
      Future<PlanContextRepository> contextRepo() async {
        final ctx = PlanContextRepository();
        await ctx.init();
        return ctx;
      }

      test('deletePlan clears the matching active pointer', () async {
        await repository.savePlan(createPlan(planId: 'uuid-1'));
        final ctx = await contextRepo();
        await ctx.setActivePlanId('student-1', 'uuid-1');

        await repository.deletePlan('student-1');

        expect((await ctx.getActivePlanId('student-1')).data, isNull);
      });

      test('deletePlan still deletes when clearing the pointer fails', () async {
        final repo = PlanRepository(
          planContextRepository: _FailingClearPlanContextRepository(),
        );
        await repo.init();
        await repo.savePlan(createPlan(planId: 'uuid-1'));
        final ctx = await contextRepo();
        await ctx.setActivePlanId('student-1', 'uuid-1');

        final result = await repo.deletePlan('student-1');

        expect(result.isSuccess, isTrue);
        expect((await repo.getAllPlans()).data, isEmpty);
        // The clear failed, so the stale pointer is still stored.
        expect((await ctx.getActivePlanId('student-1')).data, 'uuid-1');
      });

      test('loadPlanById and deletePlanById address the raw key', () async {
        await repository.savePlan(createPlan(planId: 'uuid-1'));

        expect((await repository.loadPlanById('uuid-1')).data?.planId, 'uuid-1');

        await repository.deletePlanById('uuid-1');

        expect((await repository.loadPlanById('uuid-1')).data, isNull);
      });

      test('getAllPlansForStudent scopes by student', () async {
        await repository.savePlan(createPlan(studentId: 's1', planId: 'p1'));
        await repository.savePlan(createPlan(studentId: 's2', planId: 'p2'));

        final plans = await repository.getAllPlansForStudent('s1');

        expect(plans.data!.map((p) => p.planId), ['p1']);
      });
    });

    group('getAllPlans', () {
      test('returns all stored plans', () async {
        await repository.savePlan(createPlan(studentId: 's1'));
        await repository.savePlan(createPlan(studentId: 's2'));
        await repository.savePlan(createPlan(studentId: 's3'));
        final plans = await repository.getAllPlans();
        expect(plans.data!.length, 3);
      });

      test('returns empty when no plans', () async {
        expect((await repository.getAllPlans()).data, isEmpty);
      });

      test('returns updated list after deletion', () async {
        await repository.savePlan(createPlan(studentId: 's1'));
        await repository.savePlan(createPlan(studentId: 's2'));
        await repository.deletePlan('s1');
        final plans = await repository.getAllPlans();
        expect(plans.data!.length, 1);
        expect(plans.data!.first.studentId, 's2');
      });
    });
  });
}

class _ThrowingPlanBox implements Box<PersonalLearningPlan> {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw Exception('Simulated Hive error');
  }
}

/// Plan-context repository whose box can never be opened, so reading the
/// active plan id must fail instead of silently returning `null`.
class _FailingPlanContextRepository extends PlanContextRepository {
  @override
  Future<Result<void>> init() async =>
      Result.failure('plan context box unavailable');
}

/// Plan-context repository that initializes but cannot read the pointer.
class _FailingActiveIdPlanContextRepository extends PlanContextRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<String?>> getActivePlanId(String studentId) async =>
      Result.failure('active plan id unreadable');
}

/// Plan-context repository whose pointer can be read but not cleared.
class _FailingClearPlanContextRepository extends PlanContextRepository {
  @override
  Future<Result<void>> clearActivePlanId(String studentId) async =>
      Result.failure('active plan id not clearable');
}

/// Plan-context repository that resolves the pointer but cannot clear it.
class _FailingClearPlanContextRepository extends PlanContextRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<String?>> getActivePlanId(String studentId) async =>
      Result.success('uuid-1');

  @override
  Future<Result<void>> clearActivePlanId(String studentId) async =>
      Result.failure('clear failed');
}
