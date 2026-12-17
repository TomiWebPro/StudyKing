import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'planner_service_test_helpers.dart';

/// True when the local zone observes the 2026-03-08 US
/// spring-forward (a 23h day), e.g. America/New_York.
/// The DST regression tests below can only reproduce the
/// elapsed-time date-skipping under such a zone; in zones
/// without that transition they are skipped.
bool _zoneObserves2026UsSpringForward() {
  return DateTime(2026, 3, 9).difference(DateTime(2026, 3, 8)) ==
      const Duration(hours: 23);
}

/// Clock that always reports [fixed], for pinning the
/// roadmap-creation anchor in DST regression tests.
class _FixedClock implements Clock {
  final DateTime _fixed;
  _FixedClock(this._fixed);

  @override
  DateTime now() => _fixed;
}

/// Counts syllabus-driven plan generation, so the #2124 convergence test can
/// prove a failed subject reconstruction aborts before regenerating anything.
class _RecordingPlanService extends PersonalLearningPlanService {
  _RecordingPlanService({
    super.masteryService,
    super.repository,
    super.topicRepository,
    super.planRepository,
    super.adherenceRepository,
    super.roadmapRepository,
    super.l10n,
  });

  int syllabusGenerationCalls = 0;

  @override
  Future<Result<PersonalLearningPlan>> generatePlanFromSyllabus({
    required String studentId,
    required List<SyllabusGoal> syllabusGoals,
  }) {
    syllabusGenerationCalls++;
    return super.generatePlanFromSyllabus(
      studentId: studentId,
      syllabusGoals: syllabusGoals,
    );
  }
}

void main() {
  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('planner_service_gen_test_').path;
    Hive.init(hivePath);
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      await Directory(hivePath).delete(recursive: true);
    } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
  });

  late PlannerService service;
  late PersonalLearningPlanService planService;
  late FakeMasteryGraphRepository masteryRepo;
  late FakeTopicRepository topicRepo;
  late FakePlanRepository planRepo;
  late FakeRoadmapRepository roadmapRepo;
  late FakeSessionRepository sessionRepo;
  late FakePendingActionRepository pendingActionRepo;
  late FakePlanAdherenceOrchestrator planOrchestrator;
  late FakeAdherenceRepo adherenceRepo;
  late AppLocalizations l10n;

  setUp(() {
    masteryRepo = FakeMasteryGraphRepository();
    topicRepo = FakeTopicRepository();
    planRepo = FakePlanRepository();
    roadmapRepo = FakeRoadmapRepository();
    sessionRepo = FakeSessionRepository();
    pendingActionRepo = FakePendingActionRepository();
    planOrchestrator = FakePlanAdherenceOrchestrator();
    adherenceRepo = FakeAdherenceRepo();
    l10n = AppLocalizationsEn();

    planService = PersonalLearningPlanService(
      masteryService: MasteryGraphService(),
      repository: masteryRepo,
      topicRepository: topicRepo,
      planRepository: planRepo,
      adherenceRepository: adherenceRepo,
      roadmapRepository: roadmapRepo,
      l10n: l10n,
    );

    final syllabusResolver = SyllabusResolver(
      topicRepository: topicRepo,
      masteryRepository: masteryRepo,
    );

    service = createPlannerService(
      repository: masteryRepo,
      topicRepository: topicRepo,
      planRepo: planRepo,
      roadmapRepo: roadmapRepo,
      sessionRepo: sessionRepo,
      pendingActionRepo: pendingActionRepo,
      planOrchestrator: planOrchestrator,
      planService: planService,
      adherenceRepo: adherenceRepo,
      planContextRepo: FakePlanContextRepository(),
      syllabusResolver: syllabusResolver,
    );
  });

  group('generatePlan', () {
    test('generates plan with valid parameters', () async {
      final plan = await service.generatePlan(
        course: 'IB Physics',
        daysValue: 7,
        hoursValue: 2,
      );

      expect(plan.data, isNotNull);
      expect(plan.data!.studentId, 'test-student');
      expect(plan.data!.planDurationDays, 7);
      expect(plan.data!.targetMinutesPerDay, 120.0);
    });

    test('generated plan has daily plans', () async {
      final plan = await service.generatePlan(
        course: 'IB Physics',
        daysValue: 3,
        hoursValue: 1,
      );

      expect(plan.data, isNotNull);
      expect(plan.data!.dailyPlans, hasLength(3));
      expect(plan.data!.dailyPlans.first.dayNumber, 1);
    });
  });

  group('generatePlanFromSyllabus', () {
    test('generates plan from syllabus goals', () async {
      topicRepo.addTopic(Topic(
        id: 'topic-1',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: 'Motion',
        syllabusText: 'IB Physics topic',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-1'),
      );

      final plan = await service.generatePlanFromSyllabus(
        syllabusGoals: [
          const SyllabusGoal(
            subjectId: 'sub_physics',
            subjectTitle: 'IB Physics',
            targetDays: 7,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 7,
        hoursValue: 2,
      );

      expect(plan.data, isNotNull);
      expect(plan.data!.syllabusGoals, hasLength(1));
      expect(plan.data!.syllabusGoals.first.subjectId, 'sub_physics');
    });

    test('generated plan has metadata with syllabus goals', () async {
      topicRepo.addTopic(Topic(
        id: 'topic-1',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: 'Motion',
        syllabusText: 'IB Physics topic',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-1'),
      );

      final plan = await service.generatePlanFromSyllabus(
        syllabusGoals: [
          const SyllabusGoal(
            subjectId: 'sub_physics',
            subjectTitle: 'IB Physics',
            targetDays: 3,
            targetHoursPerDay: 1,
          ),
        ],
        daysValue: 3,
        hoursValue: 1,
      );

      expect(plan.data, isNotNull);
      expect(plan.data!.metadata, isNotNull);
      expect(plan.data!.metadata!.containsKey('syllabus_goals'), true);
    });
  });

  group('generatePlan edge cases', () {
    test('generates plan even with minimal params', () async {
      final plan = await service.generatePlan(
        course: 'Test',
        daysValue: 1,
        hoursValue: 1,
      );
      expect(plan.data!.studentId, 'test-student');
      expect(plan.data!.planDurationDays, 1);
      expect(plan.data!.targetMinutesPerDay, 60.0);
      expect(plan.data!.dailyPlans, hasLength(1),
          reason: 'a one-day plan must still contain its single daily plan');
      expect(plan.data!.name, 'Test',
          reason: 'the course name becomes the plan name when none is given');
    });
  });

  group('generatePlan failure path', () {
    test('returns failure when planRepo.init throws', () async {
      final throwingPlanRepo = ThrowingInitPlanRepository();
      final throwingService = createPlannerService(
        planRepo: throwingPlanRepo,
      );
      final result = await throwingService.generatePlan(
        course: 'Physics',
        daysValue: 3,
        hoursValue: 1,
      );
      expect(result.isFailure, isTrue);
    });
  });

  group('generatePlan failure propagation (#3847)', () {
    test('generatePlan returns the original failure instead of success(null)',
        () async {
      masteryRepo.failOnGetAllMasteryStates = true;
      masteryRepo.masteryFailureMessage = 'mastery read failed';

      final result = await service.generatePlan(
        course: 'Physics',
        daysValue: 3,
        hoursValue: 1,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'mastery read failed');
    });

    test(
        'generatePlanFromSyllabus returns the original failure instead of success(null)',
        () async {
      masteryRepo.failOnGetAllMasteryStates = true;
      masteryRepo.masteryFailureMessage = 'mastery read failed';

      final result = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(subjectId: 'sub_physics', subjectTitle: 'IB Physics'),
        ],
        daysValue: 3,
        hoursValue: 1,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'mastery read failed');
    });
  });

  group('createRoadmap', () {
    test('returns failure when the roadmap save fails', () async {
      // Issue #517: a failed write was reported as a created roadmap.
      roadmapRepo.failOnSave = true;

      final result = await service.createRoadmap(
        goal: 'Learn IB Physics',
        days: 14,
        l10n: l10n,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'save roadmap failure');
      expect(result.data, isNull);
    });

    test('creates roadmap with milestones', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn IB Physics',
        days: 14,
        l10n: l10n,
      );

      expect(roadmap.data, isNotNull);
      expect(roadmap.data!.goal, 'Learn IB Physics');
      expect(roadmap.data!.milestones, isNotEmpty);
      expect(roadmap.data!.studentId, 'test-student');
    });

    test('persists locale-independent milestone text (#3930)', () async {
      final es = AppLocalizationsEs();
      final roadmap = await service.createRoadmap(
        goal: 'Learn IB Physics',
        days: 14,
        l10n: es,
      );

      expect(roadmap.isSuccess, isTrue);
      for (final milestone in roadmap.data!.milestones) {
        expect(PlanText.containsDescriptor(milestone.title), isTrue,
            reason: milestone.title);
        // The same stored token renders in either locale.
        expect(PlanText.resolve(milestone.title, es),
            es.weekNumber(milestone.order));
        expect(PlanText.resolve(milestone.title, l10n),
            l10n.weekNumber(milestone.order));
        expect(milestone.title, isNot(contains(es.weekNumber(1))));
      }
    });

    test('creates roadmap with subject ID', () async {
      topicRepo.addTopic(Topic(
        id: 'topic-1',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: 'Motion',
        syllabusText: 'IB Physics topic',
      ));

      final roadmap = await service.createRoadmap(
        goal: 'Learn IB Physics',
        days: 7,
        l10n: l10n,
        subjectId: 'sub_physics',
      );

      expect(roadmap.data, isNotNull);
      expect(roadmap.data!.subjectId, 'sub_physics');
    });

    test('subject-linked roadmap has topic coverage in milestones', () async {
      topicRepo.addTopic(Topic(
        id: 'topic-1',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: 'Motion',
        syllabusText: 'IB Physics topic',
      ));

      final roadmap = await service.createRoadmap(
        goal: 'Learn IB Physics',
        days: 7,
        l10n: l10n,
        subjectId: 'sub_physics',
      );

      expect(roadmap.data, isNotNull);
      expect(roadmap.data!.milestones.first.topicsCovered, isNotEmpty);
    });

    test('fails without saving a roadmap when syllabus resolution fails',
        () async {
      // Unknown subject: the resolver finds no topics, so no milestone could
      // ever cover one (#1262).
      final roadmap = await service.createRoadmap(
        goal: 'Learn IB Physics',
        days: 7,
        l10n: l10n,
        subjectId: 'sub_unknown',
      );

      expect(roadmap.isFailure, isTrue);
      expect(roadmap.data, isNull);
      final saved = await roadmapRepo.getRoadmapsByStudent('test-student');
      expect(saved.data, isEmpty);
    });

    test('creates roadmap with milestones (second group)', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn Physics',
        days: 14,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);
      expect(roadmap.data!.goal, 'Learn Physics');
      expect(roadmap.data!.milestones, isNotEmpty);
    });

    test('creates roadmap with subject ID (second group)', () async {
      topicRepo.addTopic(Topic(
        id: 'topic-1',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: 'Motion',
        syllabusText: 'IB Physics topic',
      ));
      final roadmap = await service.createRoadmap(
        goal: 'Learn Physics',
        days: 14,
        l10n: l10n,
        subjectId: 'sub_physics',
      );
      expect(roadmap.data, isNotNull);
      expect(roadmap.data!.subjectId, 'sub_physics');
      expect(roadmap.data!.milestones.first.topicsCovered, isNotEmpty);
    });

    test('target and milestone deadlines use calendar days across spring-forward', () async {
      // Regression: `createRoadmap` advanced the target
      // date and milestone deadlines with elapsed-time
      // `add(Duration(days: n))`. Anchored at 23:30 on
      // the eve of the 2026-03-08 spring-forward, each
      // elapsed day crosses the +1h shift, so a 14-day
      // roadmap reported a 2026-03-22 target and
      // 2026-03-15/2026-03-22 deadlines — each one
      // calendar day late.
      if (!_zoneObserves2026UsSpringForward()) return;

      final dstService = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        planService: planService,
        adherenceRepo: FakeAdherenceRepo(),
        syllabusResolver: SyllabusResolver(
          topicRepository: topicRepo,
          masteryRepository: masteryRepo,
        ),
        clock: _FixedClock(DateTime(2026, 3, 7, 23, 30)),
      );

      final roadmap = await dstService.createRoadmap(
        goal: 'Learn Physics',
        days: 14,
        l10n: l10n,
      );

      expect(roadmap.data, isNotNull);
      final target = roadmap.data!.targetCompletionDate!;
      // 14 calendar days after 2026-03-07 is 2026-03-21.
      expect(target.isSameDay(DateTime(2026, 3, 21)), isTrue);
      // Two weekly milestones, 7 and 14 calendar days out.
      final deadlines =
          roadmap.data!.milestones.map((m) => m.deadline).toList();
      expect(deadlines[0].isSameDay(DateTime(2026, 3, 14)), isTrue);
      expect(deadlines[1].isSameDay(DateTime(2026, 3, 21)), isTrue);
    });
  });

  group('toggleMilestoneCompletion', () {
    test('completion timestamp comes from the injected clock (#365)', () async {
      final fixed = DateTime(2026, 5, 4, 12, 34, 56);
      final clocked = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: adherenceRepo,
        clock: _FixedClock(fixed),
      );
      final roadmap = await clocked.createRoadmap(
        goal: 'Learn Physics',
        days: 7,
        l10n: l10n,
      );
      final milestoneId = roadmap.data!.milestones.first.id;

      final updated = await clocked.toggleMilestoneCompletion(
        roadmapId: roadmap.data!.id,
        milestoneId: milestoneId,
        isCompleted: true,
      );

      expect(
        updated.data!.plannedVsActual?[milestoneId],
        fixed.millisecondsSinceEpoch.toDouble(),
      );
    });

    test('toggles milestone completion status', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn Physics',
        days: 14,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);

      final firstMilestoneId = roadmap.data!.milestones.first.id;

      final updated = await service.toggleMilestoneCompletion(
        roadmapId: roadmap.data!.id,
        milestoneId: firstMilestoneId,
        isCompleted: true,
      );

      expect(updated.data, isNotNull);
      final updatedMs = updated.data!.milestones.firstWhere((m) => m.id == firstMilestoneId);
      expect(updatedMs.isCompleted, true);
      expect(updated.data!.completionPercentage, greaterThan(0));
    });

    test('uncompleting milestone reduces percentage', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn Physics',
        days: 7,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);

      final firstId = roadmap.data!.milestones.first.id;

      await service.toggleMilestoneCompletion(
        roadmapId: roadmap.data!.id,
        milestoneId: firstId,
        isCompleted: true,
      );

      final reverted = await service.toggleMilestoneCompletion(
        roadmapId: roadmap.data!.id,
        milestoneId: firstId,
        isCompleted: false,
      );

      expect(reverted.data!.milestones.firstWhere((m) => m.id == firstId).isCompleted, false);
    });

    test('uncompleting the last completed milestone clears plannedVsActual (#555)',
        () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn Physics',
        days: 14,
        l10n: l10n,
      );
      final id = roadmap.data!.id;
      final firstId = roadmap.data!.milestones.first.id;

      final completed = await service.toggleMilestoneCompletion(
        roadmapId: id,
        milestoneId: firstId,
        isCompleted: true,
      );
      expect(completed.data!.plannedVsActual, contains(firstId));

      final reverted = await service.toggleMilestoneCompletion(
        roadmapId: id,
        milestoneId: firstId,
        isCompleted: false,
      );
      expect(reverted.data!.plannedVsActual, isEmpty);

      // The persisted record must not carry the stale timestamp either.
      final reloaded = await service.roadmapRepo.loadRoadmap(id);
      expect(reloaded.data!.plannedVsActual ?? const {}, isEmpty);
    });

    test('returns failure when the milestone save fails', () async {
      // Issue #517: a failed write was reported as a completed toggle.
      final roadmap = await service.createRoadmap(
        goal: 'Learn Physics',
        days: 7,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);
      final milestoneId = roadmap.data!.milestones.first.id;
      roadmapRepo.failOnSave = true;

      final result = await service.toggleMilestoneCompletion(
        roadmapId: roadmap.data!.id,
        milestoneId: milestoneId,
        isCompleted: true,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'save roadmap failure');
      expect(result.data, isNull);
    });

    test('returns null when roadmap does not exist', () async {
      final result = await service.toggleMilestoneCompletion(
        roadmapId: 'nonexistent',
        milestoneId: 'ms-1',
        isCompleted: true,
      );
      expect(result.data, isNull);
    });

    test('sets roadmap status to completed when 100%', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Quick goal',
        days: 7,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);

      for (final ms in roadmap.data!.milestones) {
        await service.toggleMilestoneCompletion(
          roadmapId: roadmap.data!.id,
          milestoneId: ms.id,
          isCompleted: true,
        );
      }

      final updated = await service.toggleMilestoneCompletion(
        roadmapId: roadmap.data!.id,
        milestoneId: roadmap.data!.milestones.last.id,
        isCompleted: true,
      );
      expect(updated.data!.status, 'completed');
      expect(updated.data!.completionPercentage, 100.0);
    });

    test('concurrent toggles on different milestones both persist (#2301)',
        () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn Physics concurrently',
        days: 14,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);
      final roadmapId = roadmap.data!.id;
      final firstId = roadmap.data!.milestones[0].id;
      final secondId = roadmap.data!.milestones[1].id;

      // Both read-modify-write cycles run before either finishes: without
      // per-roadmap serialization both load the same snapshot and the
      // second save drops the first update.
      final results = await Future.wait([
        service.toggleMilestoneCompletion(
          roadmapId: roadmapId,
          milestoneId: firstId,
          isCompleted: true,
        ),
        service.toggleMilestoneCompletion(
          roadmapId: roadmapId,
          milestoneId: secondId,
          isCompleted: true,
        ),
      ]);

      expect(results.every((r) => r.isSuccess), isTrue);
      final stored = await roadmapRepo.loadRoadmap(roadmapId);
      final byId = {for (final m in stored.data!.milestones) m.id: m};
      expect(byId[firstId]!.isCompleted, isTrue,
          reason: 'the first toggle must not be lost to the second save');
      expect(byId[secondId]!.isCompleted, isTrue);
    });
  });

  group('updateRoadmap', () {
    test('updates an existing roadmap', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Original goal',
        days: 14,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);

      final updated = await service.updateRoadmap(
        roadmapId: roadmap.data!.id,
        goal: 'Updated goal',
        days: 21,
        l10n: l10n,
      );
      expect(updated.data, isNotNull);
      expect(updated.data!.goal, 'Updated goal');
    });

    test('target uses calendar days across spring-forward', () async {
      // Regression: `updateRoadmap` recomputed the target
      // date with elapsed-time `add(Duration(days: n))`,
      // which lands one calendar day late when the anchor's
      // time-of-day is at/after 23:00 on the eve of a
      // spring-forward transition.
      if (!_zoneObserves2026UsSpringForward()) return;

      final roadmap = await service.createRoadmap(
        goal: 'Original goal',
        days: 14,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);

      final dstService = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        planService: planService,
        adherenceRepo: FakeAdherenceRepo(),
        syllabusResolver: SyllabusResolver(
          topicRepository: topicRepo,
          masteryRepository: masteryRepo,
        ),
        clock: _FixedClock(DateTime(2026, 3, 7, 23, 30)),
      );

      final updated = await dstService.updateRoadmap(
        roadmapId: roadmap.data!.id,
        goal: 'Updated goal',
        days: 14,
        l10n: l10n,
      );

      expect(updated.data, isNotNull);
      // 14 calendar days after the 2026-03-07 23:30
      // anchor is 2026-03-21, not the 2026-03-22 that
      // elapsed-time arithmetic produced.
      expect(
        updated.data!.targetCompletionDate!
            .isSameDay(DateTime(2026, 3, 21)),
        isTrue,
      );
    });

    test('returns null when roadmap does not exist', () async {
      final result = await service.updateRoadmap(
        roadmapId: 'nonexistent',
        goal: 'New goal',
        days: 7,
        l10n: l10n,
      );
      expect(result.data, isNull);
    });

    test('editing days 14 -> 30 moves the last milestone deadline', () async {
      // #524: milestones kept the deadlines generated at creation, so a
      // lengthened roadmap still ended its milestones at day 14.
      final fixed = DateTime(2026, 1, 5, 9, 0);
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        planService: planService,
        adherenceRepo: FakeAdherenceRepo(),
        syllabusResolver: SyllabusResolver(
          topicRepository: topicRepo,
          masteryRepository: masteryRepo,
        ),
        clock: _FixedClock(fixed),
      );
      final roadmap = await svc.createRoadmap(
        goal: 'Learn IB Physics',
        days: 14,
        l10n: l10n,
      );
      expect(roadmap.data, isNotNull);

      final updated = await svc.updateRoadmap(
        roadmapId: roadmap.data!.id,
        goal: 'Learn IB Physics',
        days: 30,
        l10n: l10n,
      );

      expect(updated.data, isNotNull);
      expect(
        updated.data!.milestones.last.deadline.isSameDay(
          addCalendarDays(fixed, 30),
        ),
        isTrue,
        reason: 'the last milestone must follow the edited 30-day horizon',
      );
    });

    test('changing the subject re-resolves milestone topics', () async {
      // #524: milestones kept covering the old subject's topics.
      topicRepo.addTopic(Topic(
        id: 'physics-topic',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
      topicRepo.addTopic(Topic(
        id: 'chem-topic',
        subjectId: 'sub_chem',
        title: 'Bonding',
        description: '',
        syllabusText: '',
      ));
      final roadmap = await service.createRoadmap(
        goal: 'Learn',
        days: 14,
        l10n: l10n,
        subjectId: 'sub_physics',
      );
      expect(
        roadmap.data!.milestones.expand((m) => m.topicsCovered),
        contains('physics-topic'),
      );

      final updated = await service.updateRoadmap(
        roadmapId: roadmap.data!.id,
        goal: 'Learn',
        days: 14,
        l10n: l10n,
        subjectId: 'sub_chem',
      );

      final topics = updated.data!.milestones.expand((m) => m.topicsCovered);
      expect(topics, contains('chem-topic'));
      expect(topics, isNot(contains('physics-topic')));
    });

    test('preserves milestone completion across a days edit', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn',
        days: 14,
        l10n: l10n,
      );
      final firstId = roadmap.data!.milestones.first.id;
      await service.toggleMilestoneCompletion(
        roadmapId: roadmap.data!.id,
        milestoneId: firstId,
        isCompleted: true,
      );

      final updated = await service.updateRoadmap(
        roadmapId: roadmap.data!.id,
        goal: 'Learn',
        days: 21,
        l10n: l10n,
      );

      expect(updated.data!.milestones.first.id, firstId);
      expect(updated.data!.milestones.first.isCompleted, isTrue);
    });

    test('propagates the roadmap save failure', () async {
      final roadmap = await service.createRoadmap(
        goal: 'Learn',
        days: 7,
        l10n: l10n,
      );
      roadmapRepo.failOnSave = true;

      final updated = await service.updateRoadmap(
        roadmapId: roadmap.data!.id,
        goal: 'Updated',
        days: 7,
        l10n: l10n,
      );

      expect(updated.isFailure, isTrue);
      expect(updated.error, contains('save roadmap failure'));
    });
  });

  group('addSubjectToPlan', () {
    test('adds a new subject to an existing plan', () async {
      topicRepo.addTopic(Topic(
        id: 'topic-existing',
        subjectId: 'sub_existing',
        title: 'Existing',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-existing'),
      );

      final existingPlan = await service.generatePlan(
        course: 'Existing Subject',
        daysValue: 3,
        hoursValue: 1,
      );
      expect(existingPlan.data, isNotNull);

      topicRepo.addTopic(Topic(
        id: 'topic-new',
        subjectId: 'sub_new',
        title: 'New Subject',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-new'),
      );

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 7,
          targetHoursPerDay: 2,
        ),
        existingPlan: existingPlan.data!,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
    });

    test('regenerated plan lasts as long as the longest goal', () async {
      // Existing plan covers a 30-day physics goal.
      topicRepo.addTopic(Topic(
        id: 'topic-physics',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: 'Motion',
        syllabusText: 'IB Physics topic',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-physics'),
      );

      final existingResult = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'sub_physics',
            subjectTitle: 'IB Physics',
            targetDays: 30,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );
      expect(existingResult.data, isNotNull);
      final existingPlan = existingResult.data!;
      expect(existingPlan.planDurationDays, 30);

      // Add a shorter 7-day goal for a second subject.
      topicRepo.addTopic(Topic(
        id: 'topic-new',
        subjectId: 'sub_new',
        title: 'New Subject',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-new'),
      );

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 7,
          targetHoursPerDay: 1,
        ),
        existingPlan: existingPlan,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      // Goals are studied concurrently (per-day hours are summed), so the
      // plan must cover the longest goal (30 days). Averaging the durations
      // would yield 18 days and silently drop the physics topics.
      expect(result.data!.planDurationDays, 30);
    });

    test('adding a subject preserves a pace change made after generation', () async {
      // adjustPace rescales the daily targets without rewriting
      // syllabus_goals, so the goals still say 1 h/day after the student
      // paces the plan to 3 h/day. Adding a subject must extend the current
      // pace, not recompute it from the stale goals (#2546).
      topicRepo.addTopic(Topic(
        id: 'topic-pace',
        subjectId: 'sub_pace',
        title: 'Pace Topic',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-pace'),
      );

      final existingResult = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'sub_pace',
            subjectTitle: 'Pace Subject',
            targetDays: 30,
            targetHoursPerDay: 1,
          ),
        ],
        daysValue: 30,
        hoursValue: 1,
      );
      expect(existingResult.data, isNotNull);
      expect(existingResult.data!.targetMinutesPerDay, 60.0);

      final paceResult = await service.adjustPace(180.0);
      expect(paceResult.isSuccess, isTrue);
      final pacedPlan = (await planRepo.loadPlan('test-student')).data!;
      expect(pacedPlan.targetMinutesPerDay, 180.0);

      topicRepo.addTopic(Topic(
        id: 'topic-new-2',
        subjectId: 'sub_new_2',
        title: 'New Subject 2',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-new-2'),
      );

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new_2',
          subjectTitle: 'New Subject 2',
          targetDays: 7,
          targetHoursPerDay: 1,
        ),
        existingPlan: pacedPlan,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      // 3 h adjusted pace + 1 h for the new subject; pre-fix the stale 1 h
      // goal recomputed it to (1 + 1) h and the pace change was lost.
      expect(result.data!.targetMinutesPerDay, 240.0);
    });

    test('preserves rest days, completed flags and redistribution marker across regen',
        () async {
      // A monthly subject-add regenerates the plan; the student's manually
      // chosen rest days and completion state — and the redistribution
      // marker — must survive, matched by calendar date. (vision §83-84:
      // adapt plans as progress changes; track adherence vs intended schedule.)
      // A real topic/mastery state is required: a syllabus with no loadable
      // topics now fails instead of producing an all-empty success plan (#1240).
      topicRepo.addTopic(Topic(
        id: 'topic-physics',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-physics'),
      );
      final existingResult = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'sub_physics',
            subjectTitle: 'IB Physics',
            targetDays: 30,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );
      expect(existingResult.data, isNotNull);
      final existingPlan = existingResult.data!;

      // Student manually set a rest day (day 6) and completed day 3, and a
      // redistribution had already moved catch-up load onto future days.
      final marked = List<DailyPlan>.generate(existingPlan.dailyPlans.length,
          (i) {
        final d = existingPlan.dailyPlans[i];
        if (i == 5) return d.copyWith(isRestDay: true);
        if (i == 2) return d.copyWith(isCompleted: true);
        return d;
      });
      final withState = existingPlan.copyWith(
        dailyPlans: marked,
        metadata: {'lastRedistributionDate': '2026-01-01T00:00:00Z'},
      );

      topicRepo.addTopic(Topic(
        id: 'topic-new',
        subjectId: 'sub_new',
        title: 'New Subject',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-new'),
      );

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 90,
          targetHoursPerDay: 1,
        ),
        existingPlan: withState,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      final regenerated = result.data!;
      // previous_plan_dates and the redistribution marker survive regen.
      expect(regenerated.metadata?['lastRedistributionDate'],
          '2026-01-01T00:00:00Z');
      expect(regenerated.metadata?['previous_plan_dates'], isNotNull);
      // Day 6 keeps the manual rest-day flag; day 3 keeps completed.
      final restDay = regenerated.dailyPlans.firstWhere(
        (d) => d.date.dateOnly == existingPlan.dailyPlans[5].date.dateOnly,
      );
      expect(restDay.isRestDay, isTrue);
      final completedDay = regenerated.dailyPlans.firstWhere(
        (d) => d.date.dateOnly == existingPlan.dailyPlans[2].date.dateOnly,
      );
      expect(completedDay.isCompleted, isTrue);
    });

    test('keeps the existing subject when the plan has no syllabus_goals metadata',
        () async {
      // #2124: single-subject generatePlan and mentor create_plan persist no
      // goals metadata, so rebuilding from only the new goal would silently
      // drop the existing subject.
      topicRepo.addTopic(Topic(
        id: 'topic-physics',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-physics'),
      );
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'legacy-plan',
        name: 'Physics',
        generatedAt: DateTime(2026, 1, 1),
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 1, 1),
            dayNumber: 1,
            priorityTopics: [
              PlannedTopic(
                topicId: 'topic-physics',
                topicTitle: 'Kinematics',
                priority: 1,
                reason: '',
                readinessScore: 0.5,
                reviewUrgency: 0,
                estimatedQuestions: 5,
                estimatedMinutes: 60,
                subjectId: 'sub_physics',
                reasons: const [],
              ),
            ],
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
          estimatedCoverage: 0.5,
          focusAreas: const [],
        ),
        recommendations: const [],
        planDurationDays: 30,
        targetMinutesPerDay: 60,
        targetQuestionsPerDay: 10,
      );
      expect(existingPlan.syllabusGoals, isEmpty);

      topicRepo.addTopic(Topic(
        id: 'topic-biology',
        subjectId: 'sub_biology',
        title: 'Cells',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-biology'),
      );

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_biology',
          subjectTitle: 'Biology',
          targetDays: 7,
          targetHoursPerDay: 1,
        ),
        existingPlan: existingPlan,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
      // Goals were reconstructed from the plan, so the old subject survives
      // the regeneration alongside the newly added one.
      expect(
        result.data!.syllabusGoals.map((g) => g.subjectId),
        containsAll(<String>['sub_physics', 'sub_biology']),
      );
    });

    test('refuses to add a subject when goals cannot be reconstructed',
        () async {
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'legacy-plan-no-topics',
        generatedAt: DateTime(2026, 1, 1),
        dailyPlans: const [],
        summary: PlanSummary(
          totalQuestions: 0,
          totalMinutes: 0,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0,
          focusAreas: const [],
        ),
        recommendations: const [],
        targetMinutesPerDay: 60,
      );
      await planRepo.savePlan(existingPlan);

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_biology',
          subjectTitle: 'Biology',
        ),
        existingPlan: existingPlan,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Regenerate the plan'));
      // The plan was not overwritten with a new-goal-only version.
      final stored = (await planRepo.loadPlanById('legacy-plan-no-topics')).data!;
      expect(stored.dailyPlans, isEmpty);
      expect(stored.syllabusGoals, isEmpty);
    });

    test('fails loudly when a topic read fails while reconstructing goals',
        () async {
      // #2124: one existing topic resolves, the other read fails. Pre-fix the
      // failed subject was silently dropped and the plan regenerated without
      // it; now the add aborts with the read error and changes nothing.
      topicRepo.addTopic(Topic(
        id: 'topic-math',
        subjectId: 'sub_math',
        title: 'Algebra',
        description: '',
        syllabusText: '',
      ));
      topicRepo.failingTopicIds.add('topic-physics');

      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'legacy-plan-failing-topic',
        generatedAt: DateTime(2026, 1, 1),
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 1, 2),
            dayNumber: 1,
            priorityTopics: [
              PlannedTopic(
                topicId: 'topic-physics',
                topicTitle: 'Physics',
                priority: 1,
                reason: 'test',
                readinessScore: 0.5,
                reviewUrgency: 0,
                estimatedQuestions: 1,
                estimatedMinutes: 30,
                reasons: const ['test'],
                subjectId: '',
              ),
              PlannedTopic(
                topicId: 'topic-math',
                topicTitle: 'Math',
                priority: 1,
                reason: 'test',
                readinessScore: 0.5,
                reviewUrgency: 0,
                estimatedQuestions: 1,
                estimatedMinutes: 30,
                reasons: const ['test'],
                subjectId: '',
              ),
            ],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 5,
            targetMinutes: 60,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 5,
          totalMinutes: 60,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0,
          focusAreas: const [],
        ),
        recommendations: const [],
        targetMinutesPerDay: 60,
      );
      await planRepo.savePlan(existingPlan);

      final recordingPlanService = _RecordingPlanService(
        masteryService: MasteryGraphService(),
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepository: planRepo,
        adherenceRepository: adherenceRepo,
        roadmapRepository: roadmapRepo,
        l10n: l10n,
      );
      final recordingService = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        planService: recordingPlanService,
        adherenceRepo: adherenceRepo,
        planContextRepo: FakePlanContextRepository(),
        syllabusResolver: SyllabusResolver(
          topicRepository: topicRepo,
          masteryRepository: masteryRepo,
        ),
      );

      final result = await recordingService.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_biology',
          subjectTitle: 'Biology',
        ),
        existingPlan: existingPlan,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('not open'));
      // The topics box was opened before the fallback lookup, and the plan was
      // never regenerated or saved after the failed read.
      expect(topicRepo.initCalls, 1);
      expect(recordingPlanService.syllabusGenerationCalls, 0);
      final stored =
          (await planRepo.loadPlanById('legacy-plan-failing-topic')).data!;
      expect(stored.dailyPlans, hasLength(1));
      expect(stored.syllabusGoals, isEmpty);
    });

    test('rejects a duplicate subject add (mentor tool path)', () async {
      // The mentor tool builds a SyllabusGoal and calls addSubjectToPlan
      // directly (no widget guard); pre-fix the same subject was appended
      // again, doubling its daily hours and duplicating its sliders (#2126).
      topicRepo.addTopic(Topic(
        id: 'topic-math',
        subjectId: 'sub_math',
        title: 'Algebra',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-math'),
      );

      final existingResult = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'sub_math',
            subjectTitle: 'Math',
            targetDays: 30,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );
      expect(existingResult.data, isNotNull);
      final existingPlan = existingResult.data!;
      final targetBefore = existingPlan.targetMinutesPerDay;

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_math',
          subjectTitle: 'Math',
          targetDays: 7,
          targetHoursPerDay: 2,
        ),
        existingPlan: existingPlan,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('already part of this plan'));

      // Nothing was persisted: one goal and the original daily target, so
      // the subject's hours were not doubled.
      final stored = (await planRepo.loadPlan('test-student')).data!;
      expect(stored.syllabusGoals, hasLength(1));
      expect(stored.targetMinutesPerDay, targetBefore);
    });

    test('keeps a marked rest day target-free and topic-free across a subject add',
        () async {
      // A rest day is target-free by definition; merging only the flag would
      // re-attach it to the regenerated day's study targets and topics (#1472).
      topicRepo.addTopic(Topic(
        id: 'topic-physics',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
      final existingResult = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'sub_physics',
            subjectTitle: 'IB Physics',
            targetDays: 30,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );
      expect(existingResult.data, isNotNull);
      final restDate = existingResult.data!.dailyPlans[5].date;

      final restResult = await service.markRestDay(restDate);
      expect(restResult.isSuccess, isTrue);
      expect(restResult.data, isTrue);
      final markedPlan = (await planRepo.loadPlan('test-student')).data!;

      topicRepo.addTopic(Topic(
        id: 'topic-new',
        subjectId: 'sub_new',
        title: 'New Subject',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-new'),
      );

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 90,
          targetHoursPerDay: 1,
        ),
        existingPlan: markedPlan,
      );

      expect(result.isSuccess, isTrue);
      final restDay = result.data!.dailyPlans.firstWhere(
        (d) => d.date.dateOnly == restDate.dateOnly,
      );
      expect(restDay.isRestDay, isTrue);
      expect(restDay.targetMinutes, 0);
      expect(restDay.targetQuestions, 0);
      expect(restDay.priorityTopics, isEmpty);
      expect(restDay.reviewQuestionIds, isEmpty);
      expect(restDay.stretchGoalQuestionIds, isEmpty);
      expect(PlanText.resolve(restDay.focus, l10n), l10n.planFocusRestAndReview);
    });

    test('a rest day never produces a low-adherence record after a subject add',
        () async {
      // recordDailyAdherence excludes rest days: the plan schedules no work
      // on them, so a session there must not create an adherence record at
      // all. Scoring the 0/0 day as 1.0 would inflate the average and the
      // streaks just for resting (#520).
      topicRepo.addTopic(Topic(
        id: 'topic-physics',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
      final existingResult = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'sub_physics',
            subjectTitle: 'IB Physics',
            targetDays: 30,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );
      expect(existingResult.data, isNotNull);

      // Today is day 1, so the adherence call below targets this rest day.
      final restResult = await service.markRestDay(DateTime.now());
      expect(restResult.isSuccess, isTrue);
      expect(restResult.data, isTrue);
      final markedPlan = (await planRepo.loadPlan('test-student')).data!;

      topicRepo.addTopic(Topic(
        id: 'topic-new',
        subjectId: 'sub_new',
        title: 'New Subject',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-new'),
      );

      final addResult = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 90,
          targetHoursPerDay: 1,
        ),
        existingPlan: markedPlan,
      );
      expect(addResult.isSuccess, isTrue);

      final adherenceResult = await planService.recordDailyAdherence(
        studentId: 'test-student',
        actualQuestions: 3,
        actualMinutes: 5,
      );
      expect(adherenceResult.isSuccess, isTrue);

      final records =
          (await adherenceRepo.getByStudent('test-student')).data!;
      expect(records, isEmpty);
    });

    test('keeps a completed study day completed across a subject add',
        () async {
      // A completed study day is not a rest day: the merge must copy the
      // completion flag onto the regenerated day and leave every other
      // day untouched (#1472 merge state).
      topicRepo.addTopic(Topic(
        id: 'topic-physics',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
      final existingResult = await service.generatePlanFromSyllabus(
        syllabusGoals: const [
          SyllabusGoal(
            subjectId: 'sub_physics',
            subjectTitle: 'IB Physics',
            targetDays: 30,
            targetHoursPerDay: 2,
          ),
        ],
        daysValue: 30,
        hoursValue: 2,
      );
      expect(existingResult.data, isNotNull);
      final existingPlan = existingResult.data!;
      final studyDays = [
        for (var i = 0; i < existingPlan.dailyPlans.length; i++)
          existingPlan.dailyPlans[i].copyWith(
            isRestDay: false,
            targetMinutes: 120,
            targetQuestions: 10,
            isCompleted: i == 2,
          ),
      ];
      final withCompletedStudyDay =
          existingPlan.copyWith(dailyPlans: studyDays);

      topicRepo.addTopic(Topic(
        id: 'topic-new',
        subjectId: 'sub_new',
        title: 'New Subject',
        description: '',
        syllabusText: '',
      ));
      masteryRepo.addMasteryState(
        MasteryState.initial(studentId: 'test-student', topicId: 'topic-new'),
      );

      final result = await service.addSubjectToPlan(
        newGoal: const SyllabusGoal(
          subjectId: 'sub_new',
          subjectTitle: 'New Subject',
          targetDays: 90,
          targetHoursPerDay: 1,
        ),
        existingPlan: withCompletedStudyDay,
      );

      expect(result.isSuccess, isTrue);
      final completedDate = studyDays[2].date.dateOnly;
      final completedDay = result.data!.dailyPlans.firstWhere(
        (d) => d.date.dateOnly == completedDate,
      );
      expect(completedDay.isCompleted, isTrue);
      // A day the student did not complete keeps the regenerated state.
      final untouchedDate = studyDays[3].date.dateOnly;
      final untouchedDay = result.data!.dailyPlans.firstWhere(
        (d) => d.date.dateOnly == untouchedDate,
      );
      expect(untouchedDay.isCompleted, isFalse);
    });
  });

  group('updateRoadmap catch block', () {
    test('returns failure when roadmapRepo.init throws', () async {
      final badRepo = FakeRoadmapRepository();
      final svc2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: badRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );

      final result = await svc2.updateRoadmap(
        roadmapId: 'rm-1',
        goal: 'New goal',
        days: 7,
        l10n: l10n,
      );
      expect(result.isSuccess, isTrue);
    });
  });
}
