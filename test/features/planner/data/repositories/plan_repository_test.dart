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
  String? planId,
  int planDurationDays = 7,
  DateTime? generatedAt,
}) {
  final now = generatedAt ?? DateTime(2025, 1, 15);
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
            topicId: 't1',
            topicTitle: 'Algebra',
            priority: 0.9,
            reason: 'Weak area',
            readinessScore: 0.3,
            reviewUrgency: 0.8,
            estimatedQuestions: 10,
            estimatedMinutes: 30,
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
        topicId: 't1',
        reason: 'Weak',
        recommendationType: 'practice',
        priority: 0.9,
        explanations: ['needs work'],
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
        expect(stored.data!.studentId, 'custom-student');
        expect(stored.data!.planDurationDays, plan.planDurationDays);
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
        await repository.savePlan(
          createPlan(studentId: 's1', planDurationDays: 7),
        );
        await repository.savePlan(
          createPlan(studentId: 's2', planDurationDays: 14),
        );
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

      test('fails explicitly when no plan resolves', () async {
        final result = await repository.deletePlan('nonexistent');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Plan_not_found'));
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

    group('uuid-keyed plans (planId != studentId)', () {
      Future<PlanContextRepository> openContextStore() async {
        final contextRepo = PlanContextRepository();
        final initResult = await contextRepo.init();
        expect(initResult.isSuccess, isTrue);
        return contextRepo;
      }

      test('loadPlan reads the active plan id, not the student id', () async {
        final contextRepo = await openContextStore();
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(
          createPlan(
            studentId: 'student-1',
            planId: 'plan-old',
            generatedAt: DateTime(2025, 1, 10),
          ),
        );
        await scoped.savePlan(
          createPlan(
            studentId: 'student-1',
            planId: 'plan-new',
            generatedAt: DateTime(2025, 1, 20),
          ),
        );
        await contextRepo.setActivePlanId('student-1', 'plan-old');

        final stored = await scoped.loadPlan('student-1');
        expect(stored.isSuccess, isTrue);
        expect(stored.data!.planId, 'plan-old');
      });

      test('loadPlan does not scan when no active id is recorded', () async {
        await repository.savePlan(
          createPlan(
            studentId: 'student-1',
            planId: 'uuid-plan-1',
            generatedAt: DateTime(2025, 1, 20),
          ),
        );
        await repository.savePlan(
          createPlan(
            studentId: 'student-1',
            generatedAt: DateTime(2025, 1, 10),
          ),
        );

        // Only the legacy plan id (the student id) is read: the newer
        // uuid-keyed plan is not scanned for.
        final stored = await repository.loadPlan('student-1');
        expect(stored.isSuccess, isTrue);
        expect(stored.data!.planId, 'student-1');
        expect((await repository.loadPlanById('uuid-plan-1')).data, isNotNull);
      });

      test(
        'loadPlan returns null when the active id points at a missing plan',
        () async {
          final contextRepo = await openContextStore();
          final scoped = PlanRepository(planContextRepo: contextRepo);
          await scoped.init();
          await scoped.savePlan(
            createPlan(studentId: 'student-1', planId: 'uuid-plan-1'),
          );
          await contextRepo.setActivePlanId('student-1', 'missing-id');

          // The active id is the single key: no scan and no second key read.
          final stored = await scoped.loadPlan('student-1');
          expect(stored.isSuccess, isTrue);
          expect(stored.data, isNull);
        },
      );

      test('deletePlan fails explicitly when the active id points at a '
          'missing plan', () async {
        final contextRepo = await openContextStore();
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'uuid-plan-1'),
        );
        await contextRepo.setActivePlanId('student-1', 'missing-id');

        final deleted = await scoped.deletePlan('student-1');

        expect(deleted.isFailure, isTrue);
        expect(deleted.error, contains('Plan_not_found'));
        // The existing plan was not deleted by a guessed key.
        expect((await scoped.loadPlanById('uuid-plan-1')).data, isNotNull);
      });

      test('deletePlan deletes the resolved plan only', () async {
        final contextRepo = await openContextStore();
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'plan-old'),
        );
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'plan-new'),
        );
        await contextRepo.setActivePlanId('student-1', 'plan-old');

        final deleted = await scoped.deletePlan('student-1');
        expect(deleted.isSuccess, isTrue);
        expect((await scoped.loadPlanById('plan-old')).data, isNull);
        expect((await scoped.loadPlanById('plan-new')).data, isNotNull);
      });

      test(
        'deletePlan does not delete another student\'s re-keyed plan',
        () async {
          final contextRepo = await openContextStore();
          final scoped = PlanRepository(planContextRepo: contextRepo);
          await scoped.init();
          await scoped.savePlan(createPlan(studentId: 's1', planId: 'uuid-s1'));
          await scoped.savePlan(createPlan(studentId: 's2', planId: 'uuid-s2'));
          await contextRepo.setActivePlanId('s1', 'uuid-s1');

          final deleted = await scoped.deletePlan('s1');

          expect(deleted.isSuccess, isTrue);
          expect((await scoped.loadPlanById('uuid-s1')).data, isNull);
          expect((await scoped.loadPlanById('uuid-s2')).data, isNotNull);
        },
      );

      test('hasPlan and deletePlan work for a re-keyed plan through its '
          'active pointer', () async {
        final contextRepo = await openContextStore();
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(createPlan(planId: 'uuid-plan-1'));
        await contextRepo.setActivePlanId('student-1', 'uuid-plan-1');

        expect((await scoped.hasPlan('student-1')).data, isTrue);
        final deleted = await scoped.deletePlan('student-1');
        expect(deleted.isSuccess, isTrue);
        expect((await scoped.loadPlan('student-1')).data, isNull);
        expect((await scoped.getAllPlans()).data, isEmpty);
      });

      test('hasPlan and deletePlan surface a pointer failure', () async {
        final contextRepo = _StubPlanContextRepository(
          getFails: true,
          initFails: true,
        );
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(createPlan(planId: 'uuid-plan-1'));

        final has = await scoped.hasPlan('student-1');
        final deleted = await scoped.deletePlan('student-1');

        expect(has.isFailure, isTrue);
        expect(deleted.isFailure, isTrue);
        // Nothing was deleted on a failed resolution.
        expect((await scoped.getAllPlans()).data, hasLength(1));
      });

      test('loadPlanById and deletePlanById address the raw key', () async {
        await repository.savePlan(createPlan(planId: 'uuid-1'));

        expect(
          (await repository.loadPlanById('uuid-1')).data?.planId,
          'uuid-1',
        );

        await repository.deletePlanById('uuid-1');

        expect((await repository.loadPlanById('uuid-1')).data, isNull);
      });

      test('getAllPlansForStudent scopes by student', () async {
        await repository.savePlan(createPlan(studentId: 's1', planId: 'p1'));
        await repository.savePlan(createPlan(studentId: 's2', planId: 'p2'));

        final plans = await repository.getAllPlansForStudent('s1');

        expect(plans.data!.map((p) => p.planId), ['p1']);
      });

      test('hasPlan does not scan for other plans of the student', () async {
        final contextRepo = await openContextStore();
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'plan-old'),
        );
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'plan-new'),
        );
        await contextRepo.setActivePlanId('student-1', 'plan-old');
        await scoped.deletePlanById('plan-old');

        expect((await scoped.hasPlan('student-1')).data, isFalse);
        expect(
          (await scoped.getAllPlansForStudent('student-1')).data,
          hasLength(1),
        );
      });

      test('savePlan round-trips mutations under the same key', () async {
        final contextRepo = await openContextStore();
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'uuid-plan-1'),
        );
        await contextRepo.setActivePlanId('student-1', 'uuid-plan-1');

        final loaded = await scoped.loadPlan('student-1');
        final updated = loaded.data!.copyWith(planDurationDays: 14);
        await scoped.savePlan(updated);

        final stored = await scoped.loadPlanById('uuid-plan-1');
        expect(stored.data!.planDurationDays, 14);
        expect(
          (await scoped.getAllPlansForStudent('student-1')).data,
          hasLength(1),
        );
      });

      test('loadPlan fails when the plan context cannot be read', () async {
        final contextRepo = _StubPlanContextRepository(
          getFails: true,
          initFails: true,
        );
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'uuid-plan-1'),
        );

        final stored = await scoped.loadPlan('student-1');
        expect(stored.isFailure, isTrue);
        expect(contextRepo.getCalls, 1);
        expect(contextRepo.initCalls, 1);
      });

      test('loadPlan fails when the active-id re-read fails', () async {
        final contextRepo = _StubPlanContextRepository(getFails: true);
        final scoped = PlanRepository(planContextRepo: contextRepo);
        await scoped.init();
        await scoped.savePlan(
          createPlan(studentId: 'student-1', planId: 'uuid-plan-1'),
        );

        final stored = await scoped.loadPlan('student-1');
        expect(stored.isFailure, isTrue);
        // First read fails, init succeeds, the re-read fails again.
        expect(contextRepo.getCalls, 2);
        expect(contextRepo.initCalls, 1);
      });

      test(
        'loadPlan propagates a failure reading the active plan by id',
        () async {
          final contextRepo = _StubPlanContextRepository(
            activeId: 'uuid-plan-1',
          );
          final scoped = PlanRepository(planContextRepo: contextRepo);
          scoped.attachBox(_ThrowingPlanBox());

          final stored = await scoped.loadPlan('student-1');
          expect(stored.isFailure, isTrue);
          expect(stored.failure, isNotNull);
        },
      );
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

/// Hand-written fake plan-context store driving [PlanRepository]'s single
/// key resolution: an active id, a failing read, and a failing init.
class _StubPlanContextRepository extends PlanContextRepository {
  _StubPlanContextRepository({
    this.activeId,
    this.getFails = false,
    this.initFails = false,
  });

  final String? activeId;
  final bool getFails;
  final bool initFails;
  int getCalls = 0;
  int initCalls = 0;

  @override
  Future<Result<String?>> getActivePlanId(String studentId) async {
    getCalls++;
    if (getFails) return Result.failure('context read failed');
    return Result.success(activeId);
  }

  @override
  Future<Result<void>> init() async {
    initCalls++;
    if (initFails) return Result.failure('context init failed');
    return Result.success(null);
  }
}
