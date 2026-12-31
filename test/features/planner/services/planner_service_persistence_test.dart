import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'planner_service_test_helpers.dart';

PersonalLearningPlan _planWithDay({String planId = 'test-student'}) {
  final day = DateTime(2026, 1, 10);
  return PersonalLearningPlan(
    studentId: 'test-student',
    planId: planId,
    generatedAt: day,
    dailyPlans: [
      DailyPlan(
        date: day,
        dayNumber: 1,
        priorityTopics: const [],
        reviewQuestionIds: const [],
        stretchGoalQuestionIds: const [],
        targetQuestions: 10,
        targetMinutes: 60,
      ),
    ],
    summary: PlanSummary(
      totalQuestions: 10,
      totalMinutes: 60,
      newTopics: 1,
      reviewTopics: 0,
      estimatedCoverage: 1.0,
      focusAreas: const [],
    ),
    recommendations: const [],
  );
}

class _FailingDeletePlanRepository extends FakePlanRepository {
  @override
  Future<Result<void>> deletePlanById(String planId) async =>
      Result.failure('simulated delete failure');
}

/// Mirrors the real `PlanRepository.savePlan`, which never throws: a failed
/// write comes back as `Result.failure` (see `Repository.put`). Tests using
/// this fake therefore exercise the `isFailure` early-returns in
/// `PlannerService` instead of the outer catch — they fail on code that
/// discards the save `Result`.
class _FailingSavePlanRepository extends FakePlanRepository {
  bool failSaves = false;

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    if (failSaves) return Result.failure('simulated save failure');
    return super.savePlan(plan);
  }
}

class _StubGenerationPlanService extends PersonalLearningPlanService {
  _StubGenerationPlanService()
      : super(
          masteryService: MasteryGraphService(),
          repository: FakeMasteryGraphRepository(),
          topicRepository: FakeTopicRepository(),
          planRepository: FakePlanRepository(),
          adherenceRepository: FakeAdherenceRepo(),
          roadmapRepository: FakeRoadmapRepository(),
        );

  @override
  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
    String? subjectId,
  }) async {
    return Result.success(_planWithDay(planId: 'generated'));
  }

  @override
  Future<Result<PersonalLearningPlan>> generatePlanFromSyllabus({
    required String studentId,
    required List<SyllabusGoal> syllabusGoals,
  }) async {
    return Result.success(_planWithDay(planId: 'generated'));
  }
}

class _FixedClock implements Clock {
  @override
  DateTime now() => DateTime(2026, 1, 10, 9);
}

void main() {
  late FakePlanContextRepository contextRepo;

  setUp(() {
    contextRepo = FakePlanContextRepository();
  });

  group('markRestDay result propagation', () {
    test('returns failure and leaves the plan unchanged when save fails',
        () async {
      final failingRepo = _FailingSavePlanRepository();
      await failingRepo.savePlan(_planWithDay());
      final failingService = createPlannerService(
        planRepo: failingRepo,
        planContextRepo: contextRepo,
        planService: _StubGenerationPlanService(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
        clock: _FixedClock(),
      );
      failingRepo.failSaves = true;

      final result = await failingService.markRestDay(
        DateTime(2026, 1, 10),
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated save failure');

      failingRepo.failSaves = false;
      final day =
          (await failingService.loadExistingPlan()).data!.dailyPlans.single;
      expect(day.isRestDay, isFalse);
      expect(day.targetMinutes, 60);
    });
  });

  group('generatePlan result propagation', () {
    test('returns failure and does not set the active id when save fails',
        () async {
      final failingRepo = _FailingSavePlanRepository()..failSaves = true;
      final failingContext = FakePlanContextRepository();
      final failingService = createPlannerService(
        planRepo: failingRepo,
        planContextRepo: failingContext,
        planService: _StubGenerationPlanService(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
      );

      final result = await failingService.generatePlan(
        course: 'Math',
        daysValue: 7,
        hoursValue: 2,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated save failure');
      expect((await failingService.getActivePlanId()).data, isNull);
      expect((await failingService.getPlans()).data, isEmpty);
    });
  });

  group('one generation, one plan record (#660)', () {
    test('the builder writes nothing and one row is stored', () async {
      final repo = FakePlanRepository();
      final service = createPlannerService(
        planRepo: repo,
        planContextRepo: contextRepo,
        planService: PersonalLearningPlanService(
          masteryService: MasteryGraphService(),
          repository: FakeMasteryGraphRepository(),
          topicRepository: FakeTopicRepository(),
          planRepository: repo,
          planContextRepository: contextRepo,
          adherenceRepository: FakeAdherenceRepo(),
          roadmapRepository: FakeRoadmapRepository(),
        ),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
      );

      final result = await service.generatePlan(
          course: 'Math', daysValue: 7, hoursValue: 1);

      expect(result.isSuccess, isTrue, reason: '${result.error}');
      final plans = (await service.getPlans()).data!;
      expect(plans.single.planId, result.data!.planId);
      expect(plans.single.planId, isNot('test-student'));
    });

    test('a legacy twin is dropped, a lone legacy plan is kept', () async {
      final repo = FakePlanRepository();
      final service = createPlannerService(
        planRepo: repo,
        planContextRepo: contextRepo,
        planService: _StubGenerationPlanService(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
      );
      await repo.savePlan(_planWithDay());
      expect((await service.getPlans()).data!.single.planId, 'test-student');

      await repo.savePlan(_planWithDay(planId: 'uuid-copy'));
      expect((await service.getPlans()).data!.single.planId, 'uuid-copy');
    });
  });

  group('generatePlanFromSyllabus result propagation', () {
    test('returns failure and keeps the existing plan when the save fails',
        () async {
      final failingRepo = _FailingSavePlanRepository();
      await failingRepo
          .savePlan(_planWithDay(planId: 'plan-existing').copyWith(name: 'Original'));
      final failingContext = FakePlanContextRepository();
      await failingContext.setActivePlanId('test-student', 'plan-existing');
      final failingService = createPlannerService(
        planRepo: failingRepo,
        planContextRepo: failingContext,
        planService: _StubGenerationPlanService(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
      );
      failingRepo.failSaves = true;

      final result = await failingService.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'physics',
            subjectTitle: 'Physics',
            syllabusCode: 'IB',
            targetDays: 30,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 7,
        hoursValue: 2,
        existingPlanId: 'plan-existing',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated save failure');
      expect((await failingService.getActivePlanId()).data, 'plan-existing');

      failingRepo.failSaves = false;
      final stored = (await failingService.getPlans()).data!.single;
      expect(stored.planId, 'plan-existing');
      expect(stored.name, 'Original');
    });
  });

  group('addSubjectToPlan result propagation', () {
    test('returns failure when the plan save fails', () async {
      final failingRepo = _FailingSavePlanRepository()..failSaves = true;
      final failingContext = FakePlanContextRepository();
      final failingService = createPlannerService(
        planRepo: failingRepo,
        planContextRepo: failingContext,
        planService: _StubGenerationPlanService(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
      );

      final result = await failingService.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'physics',
          subjectTitle: 'Physics',
          syllabusCode: 'IB',
          targetDays: 30,
          targetHoursPerDay: 2,
        ),
        existingPlan: _planWithDay().copyWith(metadata: {
          'syllabus_goals': [
            SyllabusGoal(
              subjectId: 'sub_existing',
              subjectTitle: 'Existing',
              targetDays: 30,
              targetHoursPerDay: 2,
            ).toJson(),
          ],
        }),
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated save failure');
      expect((await failingService.getActivePlanId()).data, isNull);
      expect((await failingService.getPlans()).data, isEmpty);
    });
  });

  group('deletePlan result propagation', () {
    test('returns failure and keeps the plan and active id when delete fails',
        () async {
      final failingRepo = _FailingDeletePlanRepository();
      await failingRepo.savePlan(_planWithDay(planId: 'plan-a'));
      final failingContext = FakePlanContextRepository();
      await failingContext.setActivePlanId('test-student', 'plan-a');
      final failingService = createPlannerService(
        planRepo: failingRepo,
        planContextRepo: failingContext,
        planService: _StubGenerationPlanService(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
      );

      final result = await failingService.deletePlan('plan-a');
      expect(result.isFailure, isTrue);
      expect((await failingService.getPlans()).data, hasLength(1));
      expect((await failingService.getActivePlanId()).data, 'plan-a');
    });
  });
}
