import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'planner_service_test_helpers.dart';

PersonalLearningPlan _samplePlan({
  required String studentId,
  required String planId,
  String name = '',
}) {
  return PersonalLearningPlan(
    studentId: studentId,
    planId: planId,
    name: name,
    generatedAt: DateTime.now(),
    dailyPlans: const [],
    summary: PlanSummary(
      totalQuestions: 10,
      totalMinutes: 60,
      newTopics: 1,
      reviewTopics: 2,
      estimatedCoverage: 0.5,
      focusAreas: const [],
    ),
    recommendations: const [],
  );
}

class FakeGenerationPlanService extends PersonalLearningPlanService {
  FakeGenerationPlanService()
      : super(
          masteryService: MasteryGraphService(),
          repository: FakeMasteryGraphRepository(),
          topicRepository: FakeTopicRepository(),
          planRepository: FakePlanRepository(),
          adherenceRepository: FakeAdherenceRepo(),
          roadmapRepository: FakeRoadmapRepository(),
          questionRepository: QuestionRepository(),
        );

  int generatePlanCalls = 0;
  int generatePlanFromSyllabusCalls = 0;

  @override
  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
    String? subjectId,
  }) async {
    generatePlanCalls++;
    return Result.success(_samplePlan(
      studentId: studentId,
      planId: 'generated-$courseName',
      name: courseName,
    ));
  }

  @override
  Future<Result<PersonalLearningPlan>> generatePlanFromSyllabus({
    required String studentId,
    required List<SyllabusGoal> syllabusGoals,
  }) async {
    generatePlanFromSyllabusCalls++;
    return Result.success(_samplePlan(
      studentId: studentId,
      planId: 'generated-syllabus',
      name: 'Syllabus plan',
    ));
  }
}

void main() {
  group('PlannerService multi-plan support', () {
    late FakePlanRepository planRepo;
    late FakePlanContextRepository contextRepo;
    late PlannerService service;

    setUp(() {
      planRepo = FakePlanRepository();
      contextRepo = FakePlanContextRepository();
      service = createPlannerService(
        planRepo: planRepo,
        planContextRepo: contextRepo,
        planService: FakeGenerationPlanService(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
      );
    });

    test('a failed active-plan read is a failure, not "no plan" (#3925)',
        () async {
      contextRepo.failOnGetActive = true;

      final result = await service.getActivePlanId();

      expect(result.isFailure, isTrue);
    });

    test('getPlans returns all plans for the student', () async {
      await planRepo.savePlan(_samplePlan(
        studentId: 'test-student',
        planId: 'plan-a',
        name: 'Plan A',
      ));
      await planRepo.savePlan(_samplePlan(
        studentId: 'test-student',
        planId: 'plan-b',
        name: 'Plan B',
      ));

      final result = await service.getPlans();
      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(2));
    });

    test('generating a plan persists it and sets it active', () async {
      final result = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      final plan = result.data!;
      expect(plan.planId, isNot(equals('test-student')));

      final activeResult = await service.getActivePlanId();
      expect(activeResult.data, equals(plan.planId));

      final plans = await service.getPlans();
      expect(plans.data, hasLength(1));
    });

    test('generating multiple plans creates independent plans', () async {
      final first = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );
      final second = await service.generatePlan(
        course: 'Physics',
        daysValue: 20,
        hoursValue: 1,
      );
      expect(first.data!.planId, isNot(equals(second.data!.planId)));

      final plans = await service.getPlans();
      expect(plans.data, hasLength(2));

      final active = await service.getActivePlanId();
      expect(active.data, equals(second.data!.planId));
    });

    test('loadExistingPlan returns the active plan', () async {
      final planA = _samplePlan(studentId: 'test-student', planId: 'plan-a', name: 'A');
      final planB = _samplePlan(studentId: 'test-student', planId: 'plan-b', name: 'B');
      await planRepo.savePlan(planA);
      await planRepo.savePlan(planB);
      await contextRepo.setActivePlanId('test-student', 'plan-a');

      final result = await service.loadExistingPlan();
      expect(result.data?.planId, equals('plan-a'));
    });

    test('loadExistingPlan falls back to legacy single plan when no active id', () async {
      final legacy = _samplePlan(studentId: 'test-student', planId: 'test-student', name: 'Legacy');
      await planRepo.savePlan(legacy);

      final result = await service.loadExistingPlan();
      expect(result.data?.planId, equals('test-student'));
    });

    test('setActivePlanId rejects a plan that does not belong to the student', () async {
      final result = await service.setActivePlanId('foreign-plan');
      expect(result.isFailure, isTrue);
    });

    test('deletePlan removes the plan and clears the active selection', () async {
      final plan = _samplePlan(studentId: 'test-student', planId: 'plan-a', name: 'A');
      await planRepo.savePlan(plan);
      await contextRepo.setActivePlanId('test-student', 'plan-a');

      final deleteResult = await service.deletePlan('plan-a');
      expect(deleteResult.isSuccess, isTrue);

      final plans = await service.getPlans();
      expect(plans.data, isEmpty);

      final active = await service.getActivePlanId();
      expect(active.data, isNull);
    });

    test('deletePlan failure returns failure and leaves pointer intact',
        () async {
      final plan = _samplePlan(studentId: 'test-student', planId: 'plan-a', name: 'A');
      await planRepo.savePlan(plan);
      await contextRepo.setActivePlanId('test-student', 'plan-a');
      planRepo.failOnDelete = true;

      final deleteResult = await service.deletePlan('plan-a');
      expect(deleteResult.isFailure, isTrue);

      expect((await service.getPlans()).data, hasLength(1));
      expect((await contextRepo.getActivePlanId('test-student')).data,
          'plan-a');
    });

    test('deletePlan reports a failed active-pointer clear', () async {
      final plan = _samplePlan(studentId: 'test-student', planId: 'plan-a', name: 'A');
      await planRepo.savePlan(plan);
      await contextRepo.setActivePlanId('test-student', 'plan-a');
      contextRepo.failOnClear = true;

      final deleteResult = await service.deletePlan('plan-a');
      expect(deleteResult.isFailure, isTrue);

      // The plan itself was deleted, but the failed clear is reported
      // (pointer still points at it) instead of masked as success.
      expect((await service.getPlans()).data, isEmpty);
      expect((await contextRepo.getActivePlanId('test-student')).data,
          'plan-a');
    });

    test('deletePlan treats an active-id read failure as an error',
        () async {
      final plan = _samplePlan(studentId: 'test-student', planId: 'plan-a', name: 'A');
      await planRepo.savePlan(plan);
      await contextRepo.setActivePlanId('test-student', 'plan-a');
      contextRepo.failOnGetActive = true;

      final deleteResult = await service.deletePlan('plan-a');
      expect(deleteResult.isFailure, isTrue);

      // Nothing was deleted and the pointer was left intact.
      contextRepo.failOnGetActive = false;
      expect((await service.getPlans()).data, hasLength(1));
      expect((await contextRepo.getActivePlanId('test-student')).data,
          'plan-a');
    });

    // Regression #2286: plan-generation paths discarded savePlan
    // failures and only logged setActivePlanId failures, then returned
    // success — callers showed a success message for a plan that was
    // never persisted (addSubjectToPlan then reloaded the old plan).
    test('generatePlan returns failure when saving the plan fails', () async {
      planRepo.failOnSave = true;

      final result = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('save plan failure'));
      expect((await service.getPlans()).data, isEmpty);
      expect((await service.getActivePlanId()).data, isNull);
    });

    test('generatePlan does not report plain success when the active '
        'pointer write fails', () async {
      await planRepo.savePlan(_samplePlan(
        studentId: 'test-student',
        planId: 'plan-a',
        name: 'A',
      ));
      await contextRepo.setActivePlanId('test-student', 'plan-a');
      contextRepo.failOnSetActive = true;

      final result = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('set active plan failed'));
      // Previous active selection is untouched.
      expect((await contextRepo.getActivePlanId('test-student')).data,
          'plan-a');
    });

    // Regression #3928: a saved plan whose active-pointer write failed used
    // to stay orphaned. The pending action was reverted, so the retry
    // generated and saved a second plan and the student saw a duplicate.
    test('a retry after an active-pointer failure yields no second plan',
        () async {
      contextRepo.failOnSetActive = true;

      final first = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );
      expect(first.isFailure, isTrue);
      // The saved plan was compensated, not left behind for the retry.
      expect((await service.getPlans()).data, isEmpty);

      contextRepo.failOnSetActive = false;
      final retry = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );
      expect(retry.isSuccess, isTrue);
      final plans = (await service.getPlans()).data!;
      expect(plans, hasLength(1));
      expect(plans.single.planId, retry.data!.planId);
      expect((await service.getActivePlanId()).data, retry.data!.planId);
    });

    test('active-pointer failure with a failed compensation reports the '
        'orphan plan id', () async {
      planRepo.failOnDelete = true;
      contextRepo.failOnSetActive = true;

      final result = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('set active plan failed'));
      expect(result.error, contains('delete plan write failed'));
      final plans = (await service.getPlans()).data!;
      // Cannot be deleted: the orphan is surfaced, never hidden.
      expect(plans, hasLength(1));
      expect(result.error, contains(plans.single.planId));
    });

    test('generatePlan fails without saving when the plan repository '
        'cannot initialize', () async {
      planRepo.failOnInit = true;

      final result = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('plan init failed'));
      expect((await service.getPlans()).data, isEmpty);
    });

    test('generatePlan fails without saving when the plan context '
        'repository cannot initialize', () async {
      contextRepo.failOnInit = true;

      final result = await service.generatePlan(
        course: 'Math',
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('plan context init failed'));
      expect((await service.getPlans()).data, isEmpty);
    });

    test('generatePlanFromSyllabus returns failure when saving the plan '
        'fails', () async {
      planRepo.failOnSave = true;

      final result = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(subjectId: 's1', subjectTitle: 'Math'),
        ],
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('save plan failure'));
      expect((await service.getPlans()).data, isEmpty);
    });

    test('generatePlanFromSyllabus (existing plan) returns failure when '
        'saving the plan fails', () async {
      await planRepo.savePlan(_samplePlan(
        studentId: 'test-student',
        planId: 'plan-a',
        name: 'A',
      ));
      planRepo.failOnSave = true;

      final result = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(subjectId: 's1', subjectTitle: 'Math'),
        ],
        daysValue: 30,
        hoursValue: 2,
        existingPlanId: 'plan-a',
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('save plan failure'));
      // Stored plan is still the pre-existing one.
      final plans = (await service.getPlans()).data!;
      expect(plans, hasLength(1));
      expect(plans.single.planId, 'plan-a');
    });

    test('generatePlanFromSyllabus (existing plan) does not report plain '
        'success when the active pointer write fails', () async {
      await planRepo.savePlan(_samplePlan(
        studentId: 'test-student',
        planId: 'plan-a',
        name: 'A',
      ));
      await planRepo.savePlan(_samplePlan(
        studentId: 'test-student',
        planId: 'plan-b',
        name: 'B',
      ));
      await contextRepo.setActivePlanId('test-student', 'plan-b');
      contextRepo.failOnSetActive = true;

      final result = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(subjectId: 's1', subjectTitle: 'Math'),
        ],
        daysValue: 30,
        hoursValue: 2,
        existingPlanId: 'plan-a',
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('set active plan failed'));
      expect((await contextRepo.getActivePlanId('test-student')).data,
          'plan-b');
    });

    test('addSubjectToPlan returns failure when saving the plan fails',
        () async {
      final existing = _samplePlan(
        studentId: 'test-student',
        planId: 'plan-a',
        name: 'A',
      ).copyWith(metadata: {
        'syllabus_goals': [
          SyllabusGoal(
              subjectId: 'sub_math',
              subjectTitle: 'Math',
              targetDays: 30,
              targetHoursPerDay: 2,
            ).toJson(),
        ],
      });
      planRepo.failOnSave = true;

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 7,
          targetHoursPerDay: 1,
        ),
        existingPlan: existing,
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('save plan failure'));
    });

    test('addSubjectToPlan does not report plain success when the active '
        'pointer write fails', () async {
      final existing = _samplePlan(
        studentId: 'test-student',
        planId: 'plan-a',
        name: 'A',
      ).copyWith(metadata: {
        'syllabus_goals': [
          SyllabusGoal(
              subjectId: 'sub_math',
              subjectTitle: 'Math',
              targetDays: 30,
              targetHoursPerDay: 2,
            ).toJson(),
        ],
      });
      await contextRepo.setActivePlanId('test-student', 'plan-a');
      contextRepo.failOnSetActive = true;

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 7,
          targetHoursPerDay: 1,
        ),
        existingPlan: existing,
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('set active plan failed'));
    });

    test('switching the active plan changes loadExistingPlan result', () async {
      final planA = _samplePlan(studentId: 'test-student', planId: 'plan-a', name: 'A');
      final planB = _samplePlan(studentId: 'test-student', planId: 'plan-b', name: 'B');
      await planRepo.savePlan(planA);
      await planRepo.savePlan(planB);

      await service.setActivePlanId('plan-a');
      expect((await service.loadExistingPlan()).data?.planId, equals('plan-a'));

      await service.setActivePlanId('plan-b');
      expect((await service.loadExistingPlan()).data?.planId, equals('plan-b'));
    });
  });

  group('PlannerService daily-cap gate on generation', () {
    late FakePlanRepository planRepo;
    late FakePlanContextRepository contextRepo;
    late FakeGenerationPlanService planService;

    setUp(() {
      planRepo = FakePlanRepository();
      contextRepo = FakePlanContextRepository();
      planService = FakeGenerationPlanService();
    });

    PlannerService cappedService(int cap) => createPlannerService(
          planRepo: planRepo,
          planContextRepo: contextRepo,
          planService: planService,
          roadmapRepo: FakeRoadmapRepository(),
          sessionRepo: FakeSessionRepository(),
          pendingActionRepo: FakePendingActionRepository(),
          adherenceRepo: FakeAdherenceRepo(),
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          dailyCapMinutesProvider: () => cap,
        );

    Future<void> expectNothingPersisted() async {
      final plans = await planRepo.getAllPlansForStudent('test-student');
      expect(plans.data, isEmpty);
    }

    test('generatePlan above the daily cap is refused before generating',
        () async {
      final result = await cappedService(120)
          .generatePlan(course: 'Math', daysValue: 30, hoursValue: 3);

      expect(result.isFailure, isTrue);
      expect(result.error, contains('daily study cap'));
      expect(planService.generatePlanCalls, 0);
      await expectNothingPersisted();
    });

    test('generatePlan at exactly the daily cap still generates', () async {
      final result = await cappedService(120)
          .generatePlan(course: 'Math', daysValue: 30, hoursValue: 2);

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(planService.generatePlanCalls, 1);
    });

    test('generatePlan is not blocked when the cap is disabled (0)',
        () async {
      final result = await cappedService(0)
          .generatePlan(course: 'Math', daysValue: 30, hoursValue: 25);

      expect(result.isSuccess, isTrue);
      expect(planService.generatePlanCalls, 1);
    });

    test('generatePlanFromSyllabus above the daily cap is refused before '
        'generating', () async {
      final result = await cappedService(60).generatePlanFromSyllabus(
        syllabusGoals: [
          SyllabusGoal(
            subjectId: 's1',
            subjectTitle: 'Math',
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('daily study cap'));
      expect(planService.generatePlanFromSyllabusCalls, 0);
      await expectNothingPersisted();
    });

    test('generatePlanFromSyllabus at exactly the daily cap still generates',
        () async {
      final result = await cappedService(120).generatePlanFromSyllabus(
        syllabusGoals: [
          SyllabusGoal(
            subjectId: 's1',
            subjectTitle: 'Math',
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      expect(planService.generatePlanFromSyllabusCalls, 1);
    });
  });

  group('PlannerService.computeSyllabusDimensions', () {
    test('uses max days and sum hours, not average', () {
      final goals = [
        SyllabusGoal(subjectId: 's1', subjectTitle: 'Math', targetDays: 7, targetHoursPerDay: 2),
        SyllabusGoal(subjectId: 's2', subjectTitle: 'Physics', targetDays: 90, targetHoursPerDay: 3),
        SyllabusGoal(subjectId: 's3', subjectTitle: 'Chemistry', targetDays: 30, targetHoursPerDay: 4),
      ];
      final dims = PlannerService.computeSyllabusDimensions(goals);
      // max days = 90 (not average = 42)
      expect(dims.days, equals(90));
      // sum hours = 9 (not clamped to 24 or averaged to 3)
      expect(dims.hours, equals(9));
    });

    test('handles 12 subjects with mixed durations', () {
      // Mix of 7d, 30d, and 90d subjects at 3h/day — exercises the
      // multi-create mixed-duration scenario from the issue criteria.
      final goals = List<SyllabusGoal>.generate(12, (i) {
        final days = i % 3 == 0 ? 7 : (i % 3 == 1 ? 30 : 90);
        return SyllabusGoal(
          subjectId: 'sub-$i',
          subjectTitle: 'Subject $i',
          targetDays: days,
          targetHoursPerDay: 3,
        );
      });
      final dims = PlannerService.computeSyllabusDimensions(goals);
      expect(dims.days, equals(90)); // max
      expect(dims.hours, equals(36)); // 12 * 3, not clamped
    });

    test('returns zeros for empty list', () {
      final dims = PlannerService.computeSyllabusDimensions([]);
      expect(dims.days, equals(0));
      expect(dims.hours, equals(0));
    });
  });
}
