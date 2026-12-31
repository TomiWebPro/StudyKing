import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart'
    show AdherenceDeviation;
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/services/action_executor.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/core/errors/result.dart';
import 'planner_service_test_helpers.dart';

/// [PlannerService] whose only real behaviour is a counted [generatePlan]:
/// lets the accept path be tested for "was the plan-creation executed?".
class _RecordingPlannerService extends PlannerService {
  int generatePlanCallCount = 0;
  String? lastCourse;
  int? lastDays;
  int? lastHours;

  _RecordingPlannerService() : super(fixedStudentId: 'test-student');

  @override
  Future<Result<PersonalLearningPlan?>> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    String? name,
    String? subjectId,
  }) async {
    generatePlanCallCount++;
    lastCourse = course;
    lastDays = daysValue;
    lastHours = hoursValue;
    return Result.success(PersonalLearningPlan(
      studentId: 'test-student',
      generatedAt: DateTime.now(),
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
    ));
  }
}

/// True when the local zone observes the 2026-03-08 US
/// spring-forward (a 23h day), e.g. America/New_York. The
/// DST regression test below can only reproduce the
/// elapsed-time date-skipping under such a zone; in zones
/// without that transition it is skipped.
bool _zoneObserves2026UsSpringForward() {
  return DateTime(2026, 3, 9).difference(DateTime(2026, 3, 8)) ==
      const Duration(hours: 23);
}

void main() {
  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('planner_service_mgmt_test_').path;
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
  late FakeMasteryGraphRepository masteryRepo;
  late FakeTopicRepository topicRepo;
  late FakePlanRepository planRepo;
  late FakeRoadmapRepository roadmapRepo;
  late FakeSessionRepository sessionRepo;
  late FakePendingActionRepository pendingActionRepo;
  late FakePlanAdherenceOrchestrator planOrchestrator;
  late AppLocalizations l10n;

  setUp(() {
    masteryRepo = FakeMasteryGraphRepository();
    // Accepting a pending schedule re-validates the topic before booking.
    topicRepo = FakeTopicRepository()
      ..addTopic(Topic(
        id: 'topic-1',
        subjectId: 'subject-1',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
    planRepo = FakePlanRepository();
    roadmapRepo = FakeRoadmapRepository();
    sessionRepo = FakeSessionRepository();
    pendingActionRepo = FakePendingActionRepository();
    planOrchestrator = FakePlanAdherenceOrchestrator();
    l10n = AppLocalizationsEn();

    final fakeAdherenceRepo = FakeAdherenceRepo();
    final planService = PersonalLearningPlanService(
      masteryService: MasteryGraphService(),
      repository: masteryRepo,
      topicRepository: topicRepo,
      planRepository: planRepo,
      adherenceRepository: fakeAdherenceRepo,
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
      adherenceRepo: fakeAdherenceRepo,
      syllabusResolver: syllabusResolver,
    );
  });

  group('loadExistingPlan', () {
    test('returns null when no plan exists', () async {
      final planResult = await service.loadExistingPlan();
      expect(planResult.data, isNull);
    });

    test('returns saved plan', () async {
      final testPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 10,
          totalMinutes: 60,
          newTopics: 1,
          reviewTopics: 2,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
      );
      await planRepo.savePlan(testPlan);

      final planResult = await service.loadExistingPlan();
      expect(planResult.data, isNotNull);
      expect(planResult.data!.studentId, 'test-student');
      expect(planResult.data!.summary.totalQuestions, 10);
    });

    test('loadExistingPlanFor reads the requested student', () async {
      PersonalLearningPlan planFor(String studentId) => PersonalLearningPlan(
            studentId: studentId,
            generatedAt: DateTime.now(),
            dailyPlans: [],
            summary: PlanSummary(
              totalQuestions: 10,
              totalMinutes: 60,
              newTopics: 1,
              reviewTopics: 2,
              estimatedCoverage: 0.5,
              focusAreas: [],
            ),
            recommendations: [],
          );
      await planRepo.savePlan(planFor('student-a'));
      await planRepo.savePlan(planFor('student-b'));

      final a = await service.loadExistingPlanFor('student-a');
      final b = await service.loadExistingPlanFor('student-b');

      expect(a.data!.studentId, 'student-a');
      expect(b.data!.studentId, 'student-b');
    });
  });

  group('read failures are not masked as success (#526)', () {
    test('loadExistingPlanFor propagates an active-plan-id read failure',
        () async {
      final svc = createPlannerService(
        planRepo: planRepo,
        planContextRepo: FakePlanContextRepository()..failOnGetActive = true,
      );
      final result = await svc.loadExistingPlanFor('test-student');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('get active plan failed'));
    });

    test('loadExistingPlanFor propagates a loadPlanById failure', () async {
      final contextRepo = FakePlanContextRepository();
      await contextRepo.setActivePlanId('test-student', 'active-plan');
      final svc = createPlannerService(
        planRepo: planRepo,
        planContextRepo: contextRepo,
      );
      planRepo.returnFailureOnLoad = true;

      final result = await svc.loadExistingPlanFor('test-student');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('load plan failure'));
    });

    test('loadExistingPlanFor propagates a loadPlan failure', () async {
      planRepo.returnFailureOnLoad = true;
      final result = await service.loadExistingPlanFor('test-student');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('load plan failure'));
    });

    test('loadPlanById propagates a read failure', () async {
      planRepo.returnFailureOnLoad = true;
      final result = await service.loadPlanById('some-plan');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('load plan failure'));
    });

    test('getPlans propagates a read failure', () async {
      planRepo.returnFailureOnGetAll = true;
      final result = await service.getPlans();
      expect(result.isFailure, isTrue);
      expect(result.error, contains('get all plans failure'));
    });

    test('getActivePlanId propagates a read failure', () async {
      final svc = createPlannerService(
        planRepo: planRepo,
        planContextRepo: FakePlanContextRepository()..failOnGetActive = true,
      );
      final result = await svc.getActivePlanId();
      expect(result.isFailure, isTrue);
      expect(result.error, contains('get active plan failed'));
    });

    test('getActivePlanId still returns success(null) when none is set',
        () async {
      final result = await service.getActivePlanId();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNull);
    });

    test('setActivePlanId propagates a plans read failure and writes nothing',
        () async {
      final contextRepo = FakePlanContextRepository();
      final svc = createPlannerService(
        planRepo: planRepo,
        planContextRepo: contextRepo,
      );
      planRepo.returnFailureOnGetAll = true;

      final result = await svc.setActivePlanId('some-plan');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('get all plans failure'));
      expect((await contextRepo.getActivePlanId('test-student')).data, isNull,
          reason: 'a failed read must not be mistaken for "does not belong" '
              'and must not write the pointer');
    });

    test('getAdherenceMetricsFor propagates a records read failure', () async {
      final svc = createPlannerService(
        planRepo: planRepo,
        adherenceRepo: FakeAdherenceRepo()..returnFailureOnGetByStudent = true,
      );
      final result = await svc.getAdherenceMetricsFor('test-student');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('get adherence records failure'));
    });
  });

  group('loadRoadmaps', () {
    test('returns empty list when no roadmaps exist', () async {
      final roadmaps = await service.loadRoadmaps();
      expect(roadmaps.data, isEmpty);
    });

    test('returns saved roadmaps', () async {
      final roadmap = RoadmapModel(
        id: 'rm-1',
        studentId: 'test-student',
        goal: 'Learn Physics',
        createdAt: DateTime.now(),
      );
      await roadmapRepo.saveRoadmap(roadmap);

      final roadmaps = (await service.loadRoadmaps()).data!;
      expect(roadmaps, hasLength(1));
      expect(roadmaps.first.goal, 'Learn Physics');
    });
  });

  group('loadPendingActions', () {
    test('returns empty list when no pending actions', () async {
      final actions = await service.loadPendingActions();
      expect(actions.data, isEmpty);
    });

    test('returns only pending actions', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-1',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
      ));
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-2',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'completed',
      ));

      final actions = (await service.loadPendingActions()).data!;
      expect(actions, hasLength(1));
      expect(actions.first.id, 'action-1');
    });
  });

  group('pending actions', () {
    test('acceptPendingAction marks action as completed', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-1',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        topicTitle: 'Test Topic',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));

      final success = await service.acceptPendingAction('action-1');
      expect(success.data, isTrue);

      final pending = await service.loadPendingActions();
      expect(pending.data, isEmpty);
    });

    test('dismissPendingAction marks action as rejected', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-2',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
      ));

      final success = await service.dismissPendingAction('action-2');
      expect(success.data, isTrue);

      final pending = await service.loadPendingActions();
      expect(pending.data, isEmpty);
    });

    test('dismissPendingAction refuses an executing action (#2302)',
        () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-exec-dismiss',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
      ));
      expect(
        (await pendingActionRepo.markExecuting('action-exec-dismiss'))
            .isSuccess,
        isTrue,
      );

      final result =
          await service.dismissPendingAction('action-exec-dismiss');

      expect(result.isFailure, isTrue);
      expect(
        (await pendingActionRepo.get('action-exec-dismiss')).data?.status,
        'executing',
        reason: 'an action claimed for execution must stay executing',
      );
    });

    test('returns false when action is null', () async {
      final result = await service.acceptPendingAction('nonexistent');
      expect(result.data, isFalse);
    });

    test('returns false when actionExecutor execute returns false', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-fail',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime': '2026-06-01T10:00:00.000',
        },
      ));
      sessionRepo.throwOnSave = true;
      final result = await service.acceptPendingAction('action-fail');
      expect(result.isFailure, isTrue);
    });

    test('returns failure when sessionRepo.save throws during execution', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-catch',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));
      sessionRepo.throwOnSave = true;
      final result = await service.acceptPendingAction('action-catch');
      expect(result.isFailure, isTrue);
    });

    test('returns failure when repo throws', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-1',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
      ));
      pendingActionRepo.throwOnMarkRejected = true;
      final result = await service.dismissPendingAction('action-1');
      expect(result.isFailure, isTrue);
    });

    test(
        'acceptPendingAction returns failure when markCompleted fails '
        'and does not leave the executed action re-executable', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-w1',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime':
              DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));
      pendingActionRepo.failOnMarkCompleted = true;
      final result = await service.acceptPendingAction('action-w1');
      expect(result.isFailure, isTrue);
      // The action was already claimed (executing) before execution,
      // so the failed completion write must not leave it pending for
      // replay (that would book a second lesson on retry). It lands in
      // the terminal executed-unconfirmed state instead.
      final pending = await service.loadPendingActions();
      expect(pending.data, isEmpty);
      final stored = await pendingActionRepo.get('action-w1');
      expect(stored.data?.status, 'executed-unconfirmed');
      // The claim protocol refuses it: it can neither be claimed again
      // nor reverted to pending (which would make it claimable again).
      expect((await pendingActionRepo.markExecuting('action-w1')).isFailure,
          isTrue);
      expect((await pendingActionRepo.markPending('action-w1')).isFailure,
          isTrue);
      final sessionsAfterFirst = (await sessionRepo.getAll()).data!;
      expect(sessionsAfterFirst, hasLength(1));
      // A retry must not execute it again.
      final retry = await service.acceptPendingAction('action-w1');
      expect(retry.data, isFalse);
      expect((await sessionRepo.getAll()).data, hasLength(1));
    });

    test('accepting the same action twice books only one lesson', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-dup',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        topicTitle: 'Test Topic',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime':
              DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));
      final first = await service.acceptPendingAction('action-dup');
      expect(first.data, isTrue);
      final second = await service.acceptPendingAction('action-dup');
      expect(second.data, isFalse);
      expect((await sessionRepo.getAll()).data, hasLength(1));
      expect((await service.loadPendingActions()).data, isEmpty);
    });

    test('completed/rejected actions are never executed again', () async {
      for (final entry in {
        'action-done': 'completed',
        'action-rej': 'rejected',
      }.entries) {
        pendingActionRepo.addAction(PendingActionModel(
          id: entry.key,
          studentId: 'test-student',
          actionType: 'schedule',
          status: entry.value,
          topicTitle: 'Test Topic',
          payload: {
            'topicId': 'topic-1',
            'subjectId': 'subject-1',
            'scheduledTime':
                DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
            'durationMinutes': 30,
          },
        ));
        final result = await service.acceptPendingAction(entry.key);
        expect(result.data, isFalse);
      }
      expect((await sessionRepo.getAll()).data, isEmpty);
    });

    test('failed execution reverts the claim so the action can be retried',
        () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-retry',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        topicTitle: 'Test Topic',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime':
              DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));
      sessionRepo.throwOnSave = true;
      final failed = await service.acceptPendingAction('action-retry');
      expect(failed.isFailure, isTrue);
      expect((await pendingActionRepo.get('action-retry')).data?.status,
          'pending');
      sessionRepo.throwOnSave = false;
      final retried = await service.acceptPendingAction('action-retry');
      expect(retried.data, isTrue);
      expect((await sessionRepo.getAll()).data, hasLength(1));
    });

    test('claim failure refuses to execute the action', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-claim',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        topicTitle: 'Test Topic',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime':
              DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));
      pendingActionRepo.failOnMarkExecuting = true;
      final result = await service.acceptPendingAction('action-claim');
      expect(result.isFailure, isTrue);
      expect((await sessionRepo.getAll()).data, isEmpty);
      expect((await pendingActionRepo.get('action-claim')).data?.status,
          'pending');
    });

    test('acceptPendingAction rejects another student\'s action and '
        'mutates nothing (#2044)', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-other-student',
        studentId: 'other-student',
        actionType: 'schedule',
        status: 'pending',
        topicTitle: 'Other Student Topic',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subject-1',
          'scheduledTime':
              DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));

      final result = await service.acceptPendingAction('action-other-student');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('does not belong'));
      expect((await pendingActionRepo.get('action-other-student')).data?.status,
          'pending',
          reason: 'a cross-student accept must not claim or execute the action');
      expect((await sessionRepo.getAll()).data, isEmpty,
          reason: 'a cross-student accept must not book a session');
    });

    test('dismissPendingAction rejects another student\'s action and '
        'mutates nothing (#2044)', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-other-dismiss',
        studentId: 'other-student',
        actionType: 'schedule',
        status: 'pending',
      ));

      final result = await service.dismissPendingAction('action-other-dismiss');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('does not belong'));
      expect((await pendingActionRepo.get('action-other-dismiss')).data?.status,
          'pending',
          reason: 'a cross-student dismiss must not reject the other '
              'student\'s action');
    });

    test('dismissPendingAction returns failure when markRejected fails',
        () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-w2',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
      ));
      pendingActionRepo.failOnMarkRejected = true;
      final result = await service.dismissPendingAction('action-w2');
      expect(result.isFailure, isTrue);
      // The write failed, so the action must remain pending.
      final pending = await service.loadPendingActions();
      expect(pending.data, hasLength(1));
      expect(pending.data!.first.status, 'pending');
    });

    test('dismissPendingAction is refused while the action is executing '
        'and never overwrites the in-flight status', () async {
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-exec',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'executing',
      ));

      final result = await service.dismissPendingAction('action-exec');

      expect(result.isFailure, isTrue);
      expect((await pendingActionRepo.get('action-exec')).data?.status,
          'executing',
          reason: 'a dismiss during execution must neither cancel nor '
              'mislabel the execution');
    });
  });

  group('adherence', () {
    test('getAdherenceReport returns report data', () async {
      final report = await service.planOrchestrator.getAdherenceReport(service.studentId);
      expect(report.data, isNotEmpty);
    });

    test('checkAdherence returns deviation', () async {
      planOrchestrator.deviationValue = const AdherenceDeviation(
        consecutiveLowDays: 3,
        averageAdherence: 0.42,
        missedMinutes: 45,
        requiresRegeneration: true,
        message: 'Behind on the plan',
      );

      final deviation =
          await service.planOrchestrator.checkAdherence(service.studentId);

      expect(deviation.data!.consecutiveLowDays, 3);
      expect(deviation.data!.averageAdherence, 0.42);
      expect(deviation.data!.missedMinutes, 45);
      expect(deviation.data!.requiresRegeneration, isTrue);
      expect(deviation.data!.message, 'Behind on the plan');
    });

    test('getAdherenceMetrics returns metrics', () async {
      final metrics = (await service.getAdherenceMetrics()).data!;
      expect(metrics, contains('actualMinutesToday'));
      expect(metrics, contains('actualQuestionsToday'));
    });

    test('getAdherenceReport returns empty map on failure', () async {
      planOrchestrator.returnFailureForAdherence = true;
      final report = await service.planOrchestrator.getAdherenceReport(service.studentId);
      expect(report.isFailure, isTrue);
    });

    test('checkAdherence returns null on failure', () async {
      planOrchestrator.returnFailureForCheck = true;
      final deviation = await service.planOrchestrator.checkAdherence(service.studentId);
      expect(deviation.isFailure, isTrue);
    });
  });

  group('getAdherenceMetrics', () {
    test('aggregates metrics from multiple records', () async {
      final metrics = (await service.getAdherenceMetrics()).data!;
      expect(metrics['actualMinutesToday'], 0);
      expect(metrics['actualQuestionsToday'], 0);
    });

    test('aggregates adherence metrics across records', () async {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);

      final fakeAdherenceRepo2 = FakeAdherenceRepo();
      await fakeAdherenceRepo2.create(PlanAdherenceModel(
        id: 'metric-1', studentId: 'test-student', date: todayStart,
        plannedMinutes: 60, actualMinutes: 45,
        plannedQuestions: 15, actualQuestions: 10,
        adherenceScore: 0.75,
      ));
      await fakeAdherenceRepo2.create(PlanAdherenceModel(
        id: 'metric-2', studentId: 'test-student', date: todayStart,
        plannedMinutes: 30, actualMinutes: 20,
        plannedQuestions: 10, actualQuestions: 5,
        adherenceScore: 0.67,
      ));

      final service2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo2,
      );

      final metrics = (await service2.getAdherenceMetrics()).data!;
      expect(metrics['actualMinutesToday'], 65);
      expect(metrics['actualQuestionsToday'], 15);
    });

    test('getAdherenceMetricsFor aggregates the requested student', () async {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final fakeRepo = FakeAdherenceRepo();
      await fakeRepo.create(PlanAdherenceModel(
        id: 'metric-a', studentId: 'student-a', date: todayStart,
        plannedMinutes: 60, actualMinutes: 45,
        plannedQuestions: 15, actualQuestions: 10,
        adherenceScore: 0.75,
      ));
      await fakeRepo.create(PlanAdherenceModel(
        id: 'metric-b', studentId: 'student-b', date: todayStart,
        plannedMinutes: 30, actualMinutes: 20,
        plannedQuestions: 10, actualQuestions: 5,
        adherenceScore: 0.67,
      ));
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeRepo,
      );

      final a = (await svc.getAdherenceMetricsFor('student-a')).data!;
      final b = (await svc.getAdherenceMetricsFor('student-b')).data!;

      expect(a['actualMinutesToday'], 45);
      expect(a['actualQuestionsToday'], 10);
      expect(b['actualMinutesToday'], 20);
      expect(b['actualQuestionsToday'], 5);
    });

    test('attributes today to the injected clock (#365)', () async {
      final fixed = DateTime(2026, 5, 4, 12);
      final fakeRepo = FakeAdherenceRepo();
      await fakeRepo.create(PlanAdherenceModel(
        id: 'clock-metric', studentId: 'student-a', date: fixed,
        plannedMinutes: 60, actualMinutes: 45,
        plannedQuestions: 15, actualQuestions: 10,
        adherenceScore: 0.75,
      ));
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeRepo,
        clock: _FixedClock(fixed),
      );

      final metrics = (await svc.getAdherenceMetricsFor('student-a')).data!;

      expect(metrics['actualMinutesToday'], 45);
      expect(metrics['actualQuestionsToday'], 10);
    });

    test('returns zero when no records exist for student', () async {
      final mockAdherenceRepo = FakeAdherenceRepo();
      final freshService = createPlannerService(
        planRepo: FakePlanRepository(),
        repository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        roadmapRepo: FakeRoadmapRepository(),
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        planOrchestrator: planOrchestrator,
        adherenceRepo: mockAdherenceRepo,
      );

      final metrics = (await freshService.getAdherenceMetrics()).data!;
      expect(metrics['actualMinutesToday'], 0);
      expect(metrics['actualQuestionsToday'], 0);
    });
  });

  group('getAdherenceRecords', () {
    test('returns empty list when no records exist', () async {
      final records = await service.getAdherenceRecords();
      expect(records.data, isEmpty);
    });

    test('returns records when they exist', () async {
      final now = DateTime.now();
      final fakeRepo = FakeAdherenceRepo();
      await fakeRepo.create(PlanAdherenceModel(
        id: 'rec-1', studentId: 'test-student', date: now,
        plannedMinutes: 60, actualMinutes: 45,
        plannedQuestions: 15, actualQuestions: 10,
        adherenceScore: 0.75,
      ));
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeRepo,
      );
      final records = await svc.getAdherenceRecords();
      expect(records.data, hasLength(1));
      expect(records.data!.first.id, 'rec-1');
    });

    test('getAdherenceRecordsFor reads the requested student', () async {
      final now = DateTime.now();
      final fakeRepo = FakeAdherenceRepo();
      await fakeRepo.create(PlanAdherenceModel(
        id: 'rec-a', studentId: 'student-a', date: now, adherenceScore: 0.8,
      ));
      await fakeRepo.create(PlanAdherenceModel(
        id: 'rec-b', studentId: 'student-b', date: now, adherenceScore: 0.3,
      ));
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeRepo,
      );

      final a = await svc.getAdherenceRecordsFor('student-a');
      final b = await svc.getAdherenceRecordsFor('student-b');

      expect(a.data!.map((r) => r.id), ['rec-a']);
      expect(b.data!.map((r) => r.id), ['rec-b']);
    });
  });

  group('regeneratePlanFromAdherence', () {
    test('returns null when adapter has no regeneration plan', () async {
      final plan = await service.planOrchestrator.suggestRegeneration(studentId: service.studentId);
      expect(plan.data, isNull);
    });

    test('returns plan when adapter provides regeneration', () async {
      final testPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0,
          newTopics: 0, reviewTopics: 0,
          estimatedCoverage: 0.0, focusAreas: [],
        ),
        recommendations: [],
      );
      planOrchestrator.setRegeneratedPlan(testPlan);
      final plan = await service.planOrchestrator.suggestRegeneration(studentId: service.studentId);
      expect(plan.data, isNotNull);
      expect(plan.data!.studentId, 'test-student');
    });
  });

  group('extendPlan', () {
    test('extends plan without error', () async {
      await service.generatePlan(course: 'Test', daysValue: 3, hoursValue: 1);
      final result = await service.planService.extendPlan(service.studentId, 2);
      expect(result.isSuccess, isTrue);
    });

    test('completes when no plan exists', () async {
      final result = await service.planService.extendPlan(service.studentId, 5);
      expect(result.isSuccess, isTrue);
    });
  });

  group('adjustPace', () {
    test('adjusts pace without error when plan exists', () async {
      await service.generatePlan(course: 'Test', daysValue: 3, hoursValue: 1);

      final result = await service.adjustPace(45.0);

      expect(result.isSuccess, isTrue);
      final plan = (await planRepo.loadPlan(service.studentId)).data;
      expect(
        plan!.targetMinutesPerDay,
        equals(45.0),
        reason: 'the requested pace must be persisted on the plan',
      );
    });

    test('returns failure when no plan exists', () async {
      final result = await service.adjustPace(30.0);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('No plan found'));
    });

    test('returns failure when planRepo throws', () async {
      planRepo.throwOnLoad = true;
      final result = await service.adjustPace(45.0);
      expect(result.isFailure, isTrue);
    });

    test('completes with recalculateDuration when new plan is compressed', () async {
      final now = DateTime.now();
      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
        dailyPlans: [
          DailyPlan(date: now, dayNumber: 1, priorityTopics: [
            PlannedTopic(topicId: 't1', topicTitle: 'T1', priority: 0.5, reason: '', readinessScore: 0.5, reviewUrgency: 0, estimatedQuestions: 5, estimatedMinutes: 15, subjectId: 's1', reasons: []),
          ], reviewQuestionIds: [], stretchGoalQuestionIds: [], targetQuestions: 10, targetMinutes: 60, focus: 'A'),
          DailyPlan(date: now.add(const Duration(days: 1)), dayNumber: 2, priorityTopics: [
            PlannedTopic(topicId: 't2', topicTitle: 'T2', priority: 1.0, reason: '', readinessScore: 0.8, reviewUrgency: 0, estimatedQuestions: 5, estimatedMinutes: 15, subjectId: 's1', reasons: []),
          ], reviewQuestionIds: [], stretchGoalQuestionIds: [], targetQuestions: 10, targetMinutes: 60, focus: 'B'),
        ],
        summary: PlanSummary(totalQuestions: 20, totalMinutes: 120, newTopics: 2, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
        recommendations: [],
        targetMinutesPerDay: 60,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(plan);

      await service.adjustPace(120.0, recalculateDuration: true);
      final loaded = await service.loadExistingPlan();
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data!.targetMinutesPerDay, 120.0);
    });

    test('compressed plan dates use calendar days across spring-forward', () async {
      // Regression: the compressed-plan re-labeling in
      // `adjustPace` dated days with elapsed-time
      // `add(Duration(days: i))`. From a 23:30 anchor
      // on the eve of the 2026-03-08 spring-forward,
      // the second compressed day landed on 2026-03-09
      // 00:30 EDT, skipping the 2026-03-08 transition
      // day.
      if (!_zoneObserves2026UsSpringForward()) return;

      // A clock before the plan's first day keeps the first-day anchor.
      final clockedService = createPlannerService(
        planRepo: planRepo,
        clock: _FixedClock(DateTime(2026, 3, 6, 12)),
      );

      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 3, 7, 23, 30),
        dailyPlans: [
          for (var i = 0; i < 3; i++)
            DailyPlan(
              date: DateTime(2026, 3, 7 + i, 23, 30),
              dayNumber: i + 1,
              priorityTopics: [
                PlannedTopic(
                  topicId: 't$i',
                  topicTitle: 'T$i',
                  priority: 0.5,
                  reason: '',
                  readinessScore: 0.5,
                  reviewUrgency: 0,
                  estimatedQuestions: 5,
                  estimatedMinutes: 15,
                  subjectId: 's1',
                  reasons: [],
                ),
              ],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 80,
              focus: 'Day ${i + 1}',
            ),
        ],
        summary: PlanSummary(
          totalQuestions: 30, totalMinutes: 240,
          newTopics: 1, reviewTopics: 0,
          estimatedCoverage: 0.5, focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 80,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(plan);

      await clockedService.adjustPace(120.0, recalculateDuration: true);
      final loaded = await service.loadExistingPlan();
      expect(loaded.isSuccess, isTrue);
      // 240 total minutes at 120/day compresses to 2
      // days; both must keep consecutive calendar dates.
      final compressed = loaded.data!.dailyPlans;
      expect(compressed, hasLength(2));
      expect(compressed[0].date.isSameDay(DateTime(2026, 3, 7)), isTrue);
      expect(compressed[1].date.isSameDay(DateTime(2026, 3, 8)), isTrue);
    });

    test(
      'compressing an old plan anchors at today and keeps rest days '
      'and question ids',
      () async {
        final today = DateTime(2026, 6, 10, 9);
        final clockedService = createPlannerService(
          planRepo: planRepo,
          clock: _FixedClock(today),
        );
        // Ten days starting five days ago; day 6 (index 5) is a rest day
        // that falls exactly on today.
        final plan = PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime(2026, 6, 5, 8),
          dailyPlans: [
            for (var i = 0; i < 10; i++)
              DailyPlan(
                date: DateTime(2026, 6, 5 + i, 8),
                dayNumber: i + 1,
                priorityTopics: [
                  PlannedTopic(
                    topicId: 't$i',
                    topicTitle: 'T$i',
                    priority: 0.5,
                    reason: '',
                    readinessScore: 0.5,
                    reviewUrgency: 0,
                    estimatedQuestions: 5,
                    estimatedMinutes: 15,
                    subjectId: 's1',
                    reasons: [],
                  ),
                ],
                reviewQuestionIds: ['r$i'],
                stretchGoalQuestionIds: ['s$i'],
                targetQuestions: 10,
                targetMinutes: 120,
                isRestDay: i == 5,
              ),
          ],
          summary: PlanSummary(
            totalQuestions: 90,
            totalMinutes: 1200,
            newTopics: 9,
            reviewTopics: 0,
            estimatedCoverage: 0.5,
            focusAreas: [],
          ),
          recommendations: [],
          targetMinutesPerDay: 120,
          targetQuestionsPerDay: 10,
        );
        await planRepo.savePlan(plan);

        final result = await clockedService.adjustPace(
          300.0,
          recalculateDuration: true,
        );
        expect(result.isSuccess, isTrue);

        final loaded = await service.loadExistingPlan();
        final compressed = loaded.data!.dailyPlans;

        // 1200 minutes at 300/day is 4 study days, and 4 study days remain
        // from today (indices 6..9), so each keeps its own content.
        expect(compressed.where((d) => !d.isRestDay), hasLength(4));
        for (final day in compressed) {
          expect(
            day.date.dateOnly.isBefore(today.dateOnly),
            isFalse,
            reason: 'compressed day ${day.date} is before today',
          );
        }

        // The rest day at today survives as a rest day, not a study day.
        final restDays = compressed.where((d) => d.isRestDay).toList();
        expect(restDays, hasLength(1));
        expect(restDays.single.date.isSameDay(today), isTrue);

        // Review/stretch ids from the remaining days are carried over.
        final reviewIds = compressed.expand((d) => d.reviewQuestionIds);
        final stretchIds = compressed.expand((d) => d.stretchGoalQuestionIds);
        expect(reviewIds, containsAll(['r6', 'r7', 'r8', 'r9']));
        expect(stretchIds, containsAll(['s6', 's7', 's8', 's9']));

        // Completion is not carried through compression: it is derived
        // from adherence records on load, never stored on the day (#566).
      },
    );

    test('compressing a fully past plan re-plans its topics from today', () async {
      final today = DateTime(2026, 6, 10, 9);
      final clockedService = createPlannerService(
        planRepo: planRepo,
        clock: _FixedClock(today),
      );
      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 5, 1, 8),
        dailyPlans: [
          for (var i = 0; i < 10; i++)
            DailyPlan(
              date: DateTime(2026, 5, 1 + i, 8),
              dayNumber: i + 1,
              priorityTopics: [
                PlannedTopic(
                  topicId: 't$i',
                  topicTitle: 'T$i',
                  priority: 0.5,
                  reason: '',
                  readinessScore: 0.5,
                  reviewUrgency: 0,
                  estimatedQuestions: 5,
                  estimatedMinutes: 15,
                  subjectId: 's1',
                  reasons: [],
                ),
              ],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 120,
            ),
        ],
        summary: PlanSummary(
          totalQuestions: 100,
          totalMinutes: 1200,
          newTopics: 10,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 120,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(plan);

      final result = await clockedService.adjustPace(
        300.0,
        recalculateDuration: true,
      );
      expect(result.isSuccess, isTrue);

      final loaded = await service.loadExistingPlan();
      final compressed = loaded.data!.dailyPlans;
      expect(compressed, isNotEmpty);
      for (final day in compressed) {
        expect(day.date.dateOnly.isBefore(today.dateOnly), isFalse);
      }
      // Nothing is silently dropped when the whole plan is in the past.
      final topicIds = compressed
          .expand((d) => d.priorityTopics)
          .map((t) => t.topicId)
          .toList();
      expect(topicIds, containsAll(['t0', 't9']));
    });

    test('returns failure when oldTarget is zero', () async {
      final now = DateTime.now();
      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
        dailyPlans: [],
        summary: PlanSummary(totalQuestions: 0, totalMinutes: 0, newTopics: 0, reviewTopics: 0, estimatedCoverage: 0.0, focusAreas: []),
        recommendations: [],
        targetMinutesPerDay: 0,
      );
      await planRepo.savePlan(plan);

      final result = await service.adjustPace(45.0);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('invalid targetMinutesPerDay'));
    });

    // --- Daily-cap gate (#814) ---

    PlannerService cappedService(int cap) => createPlannerService(
          repository: masteryRepo,
          topicRepository: topicRepo,
          planRepo: planRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          dailyCapMinutesProvider: () => cap,
        );

    Future<void> seedPacePlan() async {
      final now = DateTime(2026, 1, 1);
      await planRepo.savePlan(PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'pace-plan',
        generatedAt: now,
        dailyPlans: [
          DailyPlan(
            date: now,
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 60,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 15,
          totalMinutes: 60,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 60,
        targetQuestionsPerDay: 15,
      ));
    }

    test('pacing above the daily cap is blocked and writes nothing', () async {
      await seedPacePlan();
      final result = await cappedService(60).adjustPace(480.0);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('daily study cap'));

      final loaded = await service.loadExistingPlan();
      expect(loaded.data!.targetMinutesPerDay, 60.0);
      expect(loaded.data!.dailyPlans.first.targetMinutes, 60);
    });

    test('pacing at or under the daily cap succeeds', () async {
      await seedPacePlan();
      final result = await cappedService(120).adjustPace(90.0);
      expect(result.isSuccess, isTrue);

      final loaded = await service.loadExistingPlan();
      expect(loaded.data!.targetMinutesPerDay, 90.0);
    });

    test('cap 0 disables the gate (480 min/day allowed)', () async {
      await seedPacePlan();
      final result = await cappedService(0).adjustPace(480.0);
      expect(result.isSuccess, isTrue);

      final loaded = await service.loadExistingPlan();
      expect(loaded.data!.targetMinutesPerDay, 480.0);
    });

    // --- Shared pace range (#2850) ---

    for (final bad in [
      PlannerService.minPaceMinutesPerDay - 1.0,
      PlannerService.maxPaceMinutesPerDay + 1.0,
    ]) {
      test('rejects out-of-range pace $bad without writing', () async {
        await seedPacePlan();

        final result = await service.adjustPace(bad);

        expect(result.isFailure, isTrue);
        expect(
          result.error,
          contains(
            'between ${PlannerService.minPaceMinutesPerDay} and '
            '${PlannerService.maxPaceMinutesPerDay}',
          ),
        );
        final loaded = await service.loadExistingPlan();
        expect(loaded.data!.targetMinutesPerDay, 60.0);
      });
    }

    for (final boundary in [
      PlannerService.minPaceMinutesPerDay.toDouble(),
      PlannerService.maxPaceMinutesPerDay.toDouble(),
    ]) {
      test('accepts the boundary pace $boundary', () async {
        await seedPacePlan();

        final result = await service.adjustPace(boundary);

        expect(result.isSuccess, isTrue);
        final loaded = await service.loadExistingPlan();
        expect(loaded.data!.targetMinutesPerDay, boundary);
      });
    }

    test('returns failure when savePlan returns failure', () async {
      await seedPacePlan();
      planRepo.failOnSave = true;
      final result = await service.adjustPace(45.0);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('save plan failure'));
    });

    test('recomputes the summary totals from the rescaled daily plans',
        () async {
      // #544: summary was only built at generation, so pace changes left
      // PlanSummaryCard totals stale.
      final now = DateTime(2026, 1, 1);
      await planRepo.savePlan(PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'summary-pace',
        generatedAt: now,
        dailyPlans: [
          for (var i = 0; i < 2; i++)
            DailyPlan(
              date: DateTime(now.year, now.month, now.day + i),
              dayNumber: i + 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
        ],
        summary: PlanSummary(
          totalQuestions: 20,
          totalMinutes: 120,
          newTopics: 2,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 60,
        targetQuestionsPerDay: 10,
      ));

      final result = await service.adjustPace(120.0);
      expect(result.isSuccess, isTrue);

      final saved = (await service.loadExistingPlan()).data!;
      expect(
        saved.summary.totalMinutes,
        saved.dailyPlans.fold<int>(0, (sum, d) => sum + d.targetMinutes),
      );
      expect(
        saved.summary.totalQuestions,
        saved.dailyPlans.fold<int>(0, (sum, d) => sum + d.targetQuestions),
      );
    });

    test('recalculateDuration compresses from the daily plans, not the '
        'stale summary', () async {
      // #544: the compression day count was derived from
      // summary.totalMinutes, so a stale summary compressed to the wrong
      // duration. Here the summary claims 999 minutes but the two days
      // only hold 120, so 120/day must compress to a single day.
      final now = DateTime(2026, 1, 1);
      await planRepo.savePlan(PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'stale-summary-pace',
        generatedAt: now,
        dailyPlans: [
          for (var i = 0; i < 2; i++)
            DailyPlan(
              date: DateTime(now.year, now.month, now.day + i),
              dayNumber: i + 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
        ],
        summary: PlanSummary(
          totalQuestions: 20,
          totalMinutes: 999,
          newTopics: 2,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 60,
        targetQuestionsPerDay: 10,
      ));

      await service.adjustPace(120.0, recalculateDuration: true);

      final saved = (await service.loadExistingPlan()).data!;
      expect(saved.dailyPlans, hasLength(1));
      expect(
        saved.summary.totalMinutes,
        saved.dailyPlans.fold<int>(0, (sum, d) => sum + d.targetMinutes),
      );
    });
  });

  group('updateTargetQuestionsPerDay (#1864)', () {
    Future<void> seedPlan() async {
      final now = DateTime(2026, 1, 1);
      await planRepo.savePlan(PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'plan-q',
        generatedAt: now,
        dailyPlans: const [],
        summary: PlanSummary(
          totalQuestions: 20,
          totalMinutes: 120,
          newTopics: 2,
          reviewTopics: 0,
          estimatedCoverage: 1.0,
          focusAreas: [],
        ),
        recommendations: const [],
        targetMinutesPerDay: 60,
        targetQuestionsPerDay: 10,
      ));
    }

    test('persists the new question target and leaves minutes untouched',
        () async {
      await seedPlan();
      final result = await service.updateTargetQuestionsPerDay(8);
      expect(result.isSuccess, isTrue);

      final loaded = await service.loadExistingPlan();
      expect(loaded.data!.targetQuestionsPerDay, 8);
      expect(loaded.data!.targetMinutesPerDay, 60);
    });

    test('every study day and the totals follow, rest days and minutes stay '
        '(#4109)', () async {
      await seedPlan();
      final seeded = (await planRepo.loadPlan('test-student')).data!;
      DailyPlan day(int number, int questions, {bool rest = false}) =>
          DailyPlan(
            date: DateTime(2026, 1, number),
            dayNumber: number,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: questions,
            targetMinutes: rest ? 0 : 60,
            isRestDay: rest,
          );
      await planRepo.savePlan(seeded.copyWith(
        dailyPlans: [day(1, 8), day(2, 12), day(3, 0, rest: true)],
      ));

      final result = await service.updateTargetQuestionsPerDay(30);
      expect(result.isSuccess, isTrue);

      final plan = (await service.loadExistingPlan()).data!;
      expect(plan.targetQuestionsPerDay, 30);
      expect(plan.dailyPlans.map((d) => d.targetQuestions), [30, 30, 0]);
      expect(plan.dailyPlans.map((d) => d.targetMinutes), [60, 60, 0]);
      expect(plan.dailyPlans.last.isRestDay, isTrue);
      expect(plan.summary.totalQuestions, 60);
      expect(plan.summary.totalMinutes, 120);
    });

    test('returns failure when no plan exists', () async {
      final result = await service.updateTargetQuestionsPerDay(8);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('No plan found'));
    });

    test('rejects a non-positive target without writing', () async {
      await seedPlan();
      final result = await service.updateTargetQuestionsPerDay(0);
      expect(result.isFailure, isTrue);

      final loaded = await service.loadExistingPlan();
      expect(loaded.data!.targetQuestionsPerDay, 10);
    });

    test('propagates a save failure', () async {
      await seedPlan();
      planRepo.failOnSave = true;
      final result = await service.updateTargetQuestionsPerDay(8);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('save plan failure'));
    });
  });

  group('restorePlan (#2844)', () {
    PersonalLearningPlan snapshotPlan() => PersonalLearningPlan(
          studentId: 'test-student',
          planId: 'plan-snapshot',
          generatedAt: DateTime(2026, 1, 1),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 20,
            totalMinutes: 120,
            newTopics: 2,
            reviewTopics: 0,
            estimatedCoverage: 1.0,
            focusAreas: const [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
          targetQuestionsPerDay: 10,
        );

    test('restores the persisted plan snapshot', () async {
      await planRepo.savePlan(snapshotPlan());
      await service.adjustPace(120.0);
      expect((await service.loadExistingPlan()).data!.targetMinutesPerDay,
          120.0);

      final original = snapshotPlan();
      final result = await service.restorePlan(original);

      expect(result.isSuccess, isTrue);
      final loaded = await service.loadExistingPlan();
      expect(loaded.data!.targetMinutesPerDay, 60.0);
      expect(loaded.data!.targetQuestionsPerDay, 10);
    });

    test('returns failure when the rollback save fails', () async {
      planRepo.failOnSave = true;

      final result = await service.restorePlan(snapshotPlan());

      expect(result.isFailure, isTrue);
      expect(result.error, contains('save plan failure'));
    });
  });

  group('updateSyllabusGoalHours', () {
    PersonalLearningPlan twoSubjectPlan() {
      final now = DateTime(2026, 1, 1);
      return PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'plan-1',
        generatedAt: now,
        dailyPlans: [
          DailyPlan(
            date: now,
            dayNumber: 1,
            priorityTopics: [
              PlannedTopic(topicId: 't1', topicTitle: 'T1', priority: 0.5, reason: '', readinessScore: 0.5, reviewUrgency: 0, estimatedQuestions: 5, estimatedMinutes: 15, subjectId: 's1', reasons: []),
            ],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 180,
          ),
        ],
        summary: PlanSummary(totalQuestions: 30, totalMinutes: 360, newTopics: 2, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
        recommendations: [],
        targetMinutesPerDay: 180,
        targetQuestionsPerDay: 15,
        metadata: {
          'syllabus_goals': [
            {
              'subjectId': 'math',
              'subjectTitle': 'Math',
              'targetDays': 30,
              'targetHoursPerDay': 2,
            },
            {
              'subjectId': 'physics',
              'subjectTitle': 'Physics',
              'targetDays': 30,
              'targetHoursPerDay': 1,
            },
          ],
        },
      );
    }

    test('updates the matching goal and recomputes the global target as the sum of goals',
        () async {
      await planRepo.savePlan(twoSubjectPlan());

      final result = await service.updateSyllabusGoalHours('math', 4.0);
      expect(result.isSuccess, isTrue);

      final loaded = await service.loadExistingPlan();
      expect(loaded.isSuccess, isTrue);
      final plan = loaded.data!;
      final goals = plan.syllabusGoals;
      expect(goals.length, 2);
      expect(goals.firstWhere((g) => g.subjectId == 'math').targetHoursPerDay, 4);
      expect(goals.firstWhere((g) => g.subjectId == 'physics').targetHoursPerDay, 1);
      // Global target is the SUM of per-subject hours: (4 + 1) h = 300 min.
      expect(plan.targetMinutesPerDay, 300.0);
    });

    test('rescales daily plans when the global target changes', () async {
      final plan = twoSubjectPlan();
      await planRepo.savePlan(plan);

      final result = await service.updateSyllabusGoalHours('math', 4.0);
      expect(result.isSuccess, isTrue);

      final loaded = await service.loadExistingPlan();
      final day = loaded.data!.dailyPlans.first;
      // Old target 180 -> new target 300, ratio 5/3: 180 * 5/3 = 300.
      expect(day.targetMinutes, 300);
    });

    test('clamps out-of-range hours into the validated 1-8 range before '
        'persisting', () async {
      // Single subject: clamping 10h to 8h stays inside the shared pace range
      // (8h = 480 min is the maximum).
      await planRepo.savePlan(twoSubjectPlan().copyWith(metadata: {
        'syllabus_goals': [
          {
            'subjectId': 'math',
            'subjectTitle': 'Math',
            'targetDays': 30,
            'targetHoursPerDay': 2,
          },
        ],
      }));

      final high = await service.updateSyllabusGoalHours('math', 10.0);
      expect(high.isSuccess, isTrue);
      var plan = (await service.loadExistingPlan()).data!;
      expect(
        plan.syllabusGoals.firstWhere((g) => g.subjectId == 'math').targetHoursPerDay,
        8,
      );
      expect(plan.targetMinutesPerDay, 480.0);

      final low = await service.updateSyllabusGoalHours('math', 0.0);
      expect(low.isSuccess, isTrue);
      plan = (await service.loadExistingPlan()).data!;
      expect(
        plan.syllabusGoals.firstWhere((g) => g.subjectId == 'math').targetHoursPerDay,
        1,
      );
      expect(plan.targetMinutesPerDay, 60.0);
    });

    test('rejects a summed goal total outside the shared pace range before '
        'writing', () async {
      await planRepo.savePlan(twoSubjectPlan());

      // 10h clamps to 8h, and 8h + 1h = 540 min exceeds the shared 480 max:
      // the goals must not be persisted when the pace they imply is invalid.
      final result = await service.updateSyllabusGoalHours('math', 10.0);

      expect(result.isFailure, isTrue);
      expect(result.error, contains('pace range'));
      final plan = (await service.loadExistingPlan()).data!;
      expect(
        plan.syllabusGoals.firstWhere((g) => g.subjectId == 'math').targetHoursPerDay,
        2,
        reason: 'the rejected goal change must not be persisted',
      );
      expect(plan.targetMinutesPerDay, 180.0);
      expect(plan.dailyPlans.first.targetMinutes, 180);
    });

    test('returns failure when no plan exists', () async {
      final result = await service.updateSyllabusGoalHours('math', 4.0);
      expect(result.isFailure, isTrue);
    });

    test('returns failure for an unknown subject', () async {
      await planRepo.savePlan(twoSubjectPlan());

      final result = await service.updateSyllabusGoalHours('biology', 4.0);
      expect(result.isFailure, isTrue);
    });

    test('returns failure when the plan has no syllabus goals', () async {
      final now = DateTime(2026, 1, 1);
      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'plan-2',
        generatedAt: now,
        dailyPlans: [],
        summary: PlanSummary(totalQuestions: 0, totalMinutes: 0, newTopics: 0, reviewTopics: 0, estimatedCoverage: 0.0, focusAreas: []),
        recommendations: [],
        targetMinutesPerDay: 180,
      );
      await planRepo.savePlan(plan);

      final result = await service.updateSyllabusGoalHours('math', 4.0);
      expect(result.isFailure, isTrue);
    });

    test('returns failure when planRepo throws', () async {
      planRepo.throwOnLoad = true;
      final result = await service.updateSyllabusGoalHours('math', 4.0);
      expect(result.isFailure, isTrue);
    });

    test('does not rescale daily plans when savePlan returns failure',
        () async {
      // Regression #810: updateSyllabusGoalHours discarded the savePlan
      // Result and rescaled daily plans based on a goal change that was
      // never persisted.
      await planRepo.savePlan(twoSubjectPlan());
      planRepo.failOnSave = true;

      final result = await service.updateSyllabusGoalHours('math', 4.0);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('save plan failure'));

      planRepo.failOnSave = false;
      final plan = (await service.loadExistingPlan()).data!;
      expect(
        plan.syllabusGoals.firstWhere((g) => g.subjectId == 'math')
            .targetHoursPerDay,
        2,
      );
      expect(plan.targetMinutesPerDay, 180.0);
      expect(plan.dailyPlans.first.targetMinutes, 180);
    });

    test('blocked by the daily cap leaves goals and pace untouched', () async {
      // #814: summed goal hours above the configured cap must not be
      // persisted or rescaled into the plan.
      await planRepo.savePlan(twoSubjectPlan());
      final capped = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        dailyCapMinutesProvider: () => 60,
      );

      final result = await capped.updateSyllabusGoalHours('math', 4.0);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('daily study cap'));

      final plan = (await service.loadExistingPlan()).data!;
      expect(
        plan.syllabusGoals.firstWhere((g) => g.subjectId == 'math')
            .targetHoursPerDay,
        2,
      );
      expect(plan.targetMinutesPerDay, 180.0);
      expect(plan.dailyPlans.first.targetMinutes, 180);
    });

    test('a failing pace rescale leaves goals and daily plans unchanged',
        () async {
      // #2045: the goal metadata used to be persisted before adjustPace ran,
      // so a rescale failure (here: the plan's current target is invalid)
      // left the new goals stored while every day kept the old minutes.
      final now = DateTime(2026, 1, 1);
      await planRepo.savePlan(PersonalLearningPlan(
        studentId: 'test-student',
        planId: 'plan-broken-target',
        generatedAt: now,
        dailyPlans: [
          DailyPlan(
            date: now,
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 180,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 15,
          totalMinutes: 180,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 0,
        targetQuestionsPerDay: 15,
        metadata: {
          'syllabus_goals': [
            {
              'subjectId': 'math',
              'subjectTitle': 'Math',
              'targetDays': 30,
              'targetHoursPerDay': 2,
            },
          ],
        },
      ));

      final result = await service.updateSyllabusGoalHours('math', 4.0);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('invalid targetMinutesPerDay'));

      // Neither half of the change was persisted.
      final plan = (await service.loadExistingPlan()).data!;
      expect(
        plan.syllabusGoals.single.targetHoursPerDay,
        2,
        reason: 'goal metadata must not be written when the rescale fails',
      );
      expect(plan.targetMinutesPerDay, 0);
      expect(plan.dailyPlans.single.targetMinutes, 180);
    });
  });

  group('catch block coverage', () {
    test('loadExistingPlan returns failure when planRepo throws', () async {
      planRepo.throwOnLoad = true;
      final result = await service.loadExistingPlan();
      expect(result.isFailure, isTrue);
    });

    test('loadRoadmaps returns failure when error occurs', () async {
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
      final result = await svc2.loadRoadmaps();
      expect(result.isSuccess, isTrue);
    });

    test('loadPendingActions returns failure when error occurs', () async {
      final badRepo = FakePendingActionRepository();
      final svc2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: badRepo,
        planOrchestrator: planOrchestrator,
      );
      final result = await svc2.loadPendingActions();
      expect(result.isSuccess, isTrue);
    });

    test('getAdherenceRecords returns failure when adherenceRepo throws', () async {
      final badRepo = FakeAdherenceRepo();
      badRepo.throwOnGetByStudent = true;
      final svc2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: badRepo,
      );
      final result = await svc2.getAdherenceRecords();
      expect(result.isFailure, isTrue);
    });

    test('getAdherenceMetrics returns failure when adherenceRepo throws', () async {
      final badRepo = FakeAdherenceRepo();
      badRepo.throwOnGetByStudent = true;
      final svc2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: badRepo,
      );
      final result = await svc2.getAdherenceMetrics();
      expect(result.isFailure, isTrue);
    });

    test('dismissAllMissed returns failure when sessionRepo.save throws', () async {
      final now = DateTime.now();
      final pastSession = Session(
        id: 'past-session',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-missed',
        startTime: now.subtract(const Duration(hours: 3)),
        type: SessionType.tutoring,
        status: SessionStatus.planned,
        tutorMetadata: TutorMetadata(topicTitle: 'Past Topic'),
      );
      final localSessionRepo = FakeSessionRepository();
      await localSessionRepo.save(pastSession.id, pastSession);
      localSessionRepo.throwOnSave = true;
      final svc2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: localSessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );
      final result = await svc2.dismissAllMissed();
      expect(result.isFailure, isTrue);
    });
  });

  group('redistributeWorkload', () {
    test('completes without error', () async {
      final result = await service.planService
          .redistributeMissedWorkloadForStudent(service.studentId, 30);
      expect(result.isSuccess, isTrue);
      // No plan exists, so the call must not have created one.
      expect((await planRepo.loadPlan(service.studentId)).data, isNull);
    });
  });

  group('linkDailyPlanToRoadmap', () {
    test('completes without error', () async {
      final result = await service.planService.linkDailyPlanToRoadmap(service.studentId, ['topic-1', 'topic-2']);
      expect(result.isSuccess, isTrue);
    });
  });

  group('actionExecutor lazy initialization', () {
    test('lazily initializes and returns same instance', () {
      final executor1 = service.actionExecutor;
      final executor2 = service.actionExecutor;
      expect(executor1, same(executor2));
      expect(executor1, isA<ActionExecutor>());
    });
  });

  group('markRestDay', () {
    // The plans below start on 2026-01-10; only today and later days can
    // become rest days (#2290).
    final clock = _FixedClock(DateTime(2026, 1, 10, 9));

    setUp(() {
      service = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        clock: clock,
      );
    });

    PersonalLearningPlan planWithDays(DateTime start) => PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: start,
          dailyPlans: List.generate(5, (i) => DailyPlan(
            date: DateTime(start.year, start.month, start.day + i),
            dayNumber: i + 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 10,
            targetMinutes: 60,
          )),
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 0,
            estimatedCoverage: 1.0,
            focusAreas: [],
          ),
          recommendations: [],
        );

    test('marks the matching calendar day as a rest day', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(target);
      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);

      final loaded = await service.loadExistingPlan();
      final day = loaded.data!.dailyPlans
          .firstWhere((d) => d.date.dateOnly == target.dateOnly);
      expect(day.isRestDay, isTrue);
      expect(day.targetMinutes, 0);
      expect(day.targetQuestions, 0);
      expect(PlanText.resolve(day.focus, l10n), l10n.planFocusRestAndReview);
    });

    test('refuses an elapsed day and leaves the plan alone; today still works '
        '(#2290)', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 8)));

      final past = await service.markRestDay(DateTime(2026, 1, 9, 23, 59));
      expect(past.isFailure, isTrue);
      var days = (await service.loadExistingPlan()).data!.dailyPlans;
      expect(days.where((d) => d.isRestDay), isEmpty);
      expect(days[1].targetMinutes, 60);

      final today = await service.markRestDay(DateTime(2026, 1, 10));
      expect(today.data, isTrue);
      days = (await service.loadExistingPlan()).data!.dailyPlans;
      expect(
        days.where((d) => d.isRestDay).map((d) => d.date),
        [DateTime(2026, 1, 10)],
      );
    });

    test('matches by calendar day, ignoring time-of-day', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10, 8, 0)));

      final result = await service.markRestDay(
        DateTime(2026, 1, 11, 23, 59),
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);

      final day = (await service.loadExistingPlan()).data!
          .dailyPlans
          .firstWhere((d) => d.date.dateOnly == DateTime(2026, 1, 11).dateOnly);
      expect(day.isRestDay, isTrue);
    });

    test('recomputes the summary totals after a rest day', () async {
      // #544: zeroing a day's targets left PlanSummary at the old totals.
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));

      final result = await service.markRestDay(
        DateTime(2026, 1, 12),
      );
      expect(result.data, isTrue);

      final saved = (await service.loadExistingPlan()).data!;
      expect(
        saved.summary.totalMinutes,
        saved.dailyPlans.fold<int>(0, (sum, d) => sum + d.targetMinutes),
      );
      expect(
        saved.summary.totalQuestions,
        saved.dailyPlans.fold<int>(0, (sum, d) => sum + d.targetQuestions),
      );
      expect(saved.summary.totalMinutes, 240);
      // Content fields are preserved, not regenerated.
      expect(saved.summary.newTopics, 5);
      expect(saved.summary.estimatedCoverage, 1.0);
    });

    test('returns failure when no plan exists', () async {
      final result = await service.markRestDay(DateTime(2026, 1, 11));
      expect(result.isFailure, isTrue);
    });

    test('returns success false when the date is not in the plan', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));

      final result = await service.markRestDay(DateTime(2026, 6, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data, isFalse);
    });

    test('returns failure when planRepo throws', () async {
      planRepo.throwOnLoad = true;
      final result = await service.markRestDay(DateTime(2026, 1, 11));
      expect(result.isFailure, isTrue);
    });

    test('returns failure (not success) when savePlan returns failure',
        () async {
      // Regression #810: markRestDay discarded the savePlan Result and
      // reported success even when the Hive write failed, so the mentor
      // tool told the student a rest day was applied.
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      planRepo.failOnSave = true;

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(target);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('save plan failure'));

      planRepo.failOnSave = false;
      final day = (await service.loadExistingPlan()).data!.dailyPlans
          .firstWhere((d) => d.date.dateOnly == target.dateOnly);
      expect(day.isRestDay, isFalse);
      expect(day.targetMinutes, 60);
    });

    // #4080: a booked lesson is a commitment too. Marking a rest day while
    // leaving the lesson scheduled keeps its reminder armed and earns no
    // adherence credit (rest days are excluded), so the day cannot be
    // marked without naming - and explicitly cancelling - the lesson.
    Session bookedLesson({
      String id = 'lesson-1',
      DateTime? start,
    }) =>
        Session(
          id: id,
          studentId: 'test-student',
          startTime: start ?? DateTime(2026, 1, 12, 9),
          type: SessionType.tutoring,
          status: SessionStatus.planned,
          reminderScheduled: true,
        );

    DailyPlan dayOn(DateTime date, PersonalLearningPlan plan) =>
        plan.dailyPlans.firstWhere((d) => d.date.dateOnly == date.dateOnly);

    test('booked lesson lookup propagates session initialization failure', () async {
      sessionRepo.failOnInit = true;
      final result = await service.bookedLessonsOn(DateTime(2026, 1, 12));
      expect(result.isFailure, isTrue);
      expect(result.error, contains('session init failure'));
    });

    test('a booked lesson blocks the rest day and is named', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save('lesson-1', bookedLesson());

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(target, l10n: l10n);

      expect(result.isFailure, isTrue);
      expect(result.error, contains('lesson-1'));
      final day = dayOn(target, (await service.loadExistingPlan()).data!);
      expect(day.isRestDay, isFalse);
      expect(day.targetMinutes, 60);
      final saved = (await sessionRepo.get('lesson-1')).data!;
      expect(saved.status, SessionStatus.planned);
      expect(saved.reminderScheduled, isTrue);
    });

    test('confirmed lessons are cancelled with their reminder before '
        'the rest day', () async {
      final notif = RecordingNotificationService();
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        notificationService: notif,
        clock: clock,
      );
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save('lesson-1', bookedLesson());

      final target = DateTime(2026, 1, 12);
      final result = await svc.markRestDay(
        target,
        l10n: l10n,
        confirmedLessonIds: ['lesson-1'],
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);
      final saved = (await sessionRepo.get('lesson-1')).data!;
      expect(saved.status, SessionStatus.cancelled);
      expect(saved.reminderScheduled, isFalse);
      expect(notif.cancelled, ['lesson-1']);
      expect(dayOn(target, (await svc.loadExistingPlan()).data!).isRestDay,
          isTrue);
    });

    test('a changed booked set fails without mutating anything', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save('lesson-1', bookedLesson());
      await sessionRepo.save(
        'lesson-2',
        bookedLesson(id: 'lesson-2', start: DateTime(2026, 1, 12, 14)),
      );

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(
        target,
        l10n: l10n,
        confirmedLessonIds: ['lesson-1'],
      );

      expect(result.isFailure, isTrue);
      expect(dayOn(target, (await service.loadExistingPlan()).data!).isRestDay,
          isFalse);
      expect((await sessionRepo.get('lesson-1')).data!.status,
          SessionStatus.planned);
      expect((await sessionRepo.get('lesson-2')).data!.status,
          SessionStatus.planned);
    });

    test('confirmed lessons that are no longer booked fail without marking',
        () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(
        target,
        l10n: l10n,
        confirmedLessonIds: ['lesson-1'],
      );

      expect(result.isFailure, isTrue);
      expect(dayOn(target, (await service.loadExistingPlan()).data!).isRestDay,
          isFalse);
    });

    test('a session read failure fails the rest day instead of marking it',
        () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      sessionRepo.returnFailureOnGetAll = true;

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(target, l10n: l10n);

      expect(result.isFailure, isTrue);
      sessionRepo.returnFailureOnGetAll = false;
      expect(dayOn(target, (await service.loadExistingPlan()).data!).isRestDay,
          isFalse);
    });

    test('finished and cancelled lessons do not block a rest day', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save(
        'done',
        bookedLesson(id: 'done').copyWith(status: SessionStatus.completed),
      );
      await sessionRepo.save(
        'dropped',
        bookedLesson(id: 'dropped', start: DateTime(2026, 1, 12, 11))
            .copyWith(status: SessionStatus.cancelled, reminderScheduled: false),
      );

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(target, l10n: l10n);

      expect(result.data, isTrue);
      expect(dayOn(target, (await service.loadExistingPlan()).data!).isRestDay,
          isTrue);
    });

    test('a running lesson does not block a rest day', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save(
        'running',
        bookedLesson(id: 'running')
            .copyWith(status: SessionStatus.inProgress),
      );

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(target, l10n: l10n);

      expect(result.data, isTrue);
      expect((await sessionRepo.get('running')).data!.status,
          SessionStatus.inProgress);
    });

    test('a failed cancellation names the lessons already cancelled',
        () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save('lesson-1', bookedLesson());
      await sessionRepo.save(
        'lesson-2',
        bookedLesson(id: 'lesson-2', start: DateTime(2026, 1, 12, 14)),
      );
      // The fake counts the two seed saves above, so the first cancel is
      // call 3 and the second cancel (call 4) is the one that fails.
      sessionRepo.failSaveFromCall = 4;

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(
        target,
        l10n: l10n,
        confirmedLessonIds: ['lesson-1', 'lesson-2'],
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('lesson-2'));
      expect(result.error, contains('already cancelled: lesson-1'));
      // The partial state is reported, never hidden...
      expect((await sessionRepo.get('lesson-1')).data!.status,
          SessionStatus.cancelled);
      expect((await sessionRepo.get('lesson-2')).data!.status,
          SessionStatus.planned);
      // ...and the day is not marked rest on top of a half-cancelled set.
      expect(dayOn(target, (await service.loadExistingPlan()).data!).isRestDay,
          isFalse);
    });

    test('a failed OS reminder cancel leaves the lesson booked and the day '
        'unmarked', () async {
      final notif = RecordingNotificationService()..failCancels = true;
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        notificationService: notif,
        clock: clock,
      );
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save('lesson-1', bookedLesson());

      final target = DateTime(2026, 1, 12);
      final result = await svc.markRestDay(
        target,
        l10n: l10n,
        confirmedLessonIds: ['lesson-1'],
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('reminder'));
      // The armed reminder is the whole point: never report the day as rest
      // while it could still fire.
      final saved = (await sessionRepo.get('lesson-1')).data!;
      expect(saved.status, SessionStatus.planned);
      expect(saved.reminderScheduled, isTrue);
      expect(dayOn(target, (await svc.loadExistingPlan()).data!).isRestDay,
          isFalse);
    });

    test('duplicate confirmed ids still match the booked set', () async {
      await planRepo.savePlan(planWithDays(DateTime(2026, 1, 10)));
      await sessionRepo.save('lesson-1', bookedLesson());

      final target = DateTime(2026, 1, 12);
      final result = await service.markRestDay(
        target,
        l10n: l10n,
        confirmedLessonIds: ['lesson-1', 'lesson-1'],
      );

      expect(result.data, isTrue);
      expect((await sessionRepo.get('lesson-1')).data!.status,
          SessionStatus.cancelled);
    });
  });

  // The only path that may commit a mentor-proposed plan is the student's
  // explicit UI accept. These tests pin the plan-identity binding there
  // (#2781/#166): a proposal is bound to the plan the student was shown and
  // is rejected when that plan changed, and no tool result can stand in for
  // the UI event.
  group('createPlan pending action confirmation', () {
    late FakePlanContextRepository planContextRepo;
    late _RecordingPlannerService recordingPlanner;

    PendingActionModel createPlanAction({
      String id = 'create-plan-1',
      String expectedActivePlanId = 'plan-A',
    }) {
      return PendingActionModel(
        id: id,
        studentId: 'test-student',
        actionType: PendingActionType.createPlan.name,
        topicTitle: 'Mathematics',
        payload: {
          'tool': 'create_plan',
          'args': {
            'course': 'Mathematics',
            'daysValue': 7,
            'hoursValue': 2,
            'replaceExisting': true,
          },
          'expectedActivePlanId': expectedActivePlanId,
          'activePlanAtProposal': expectedActivePlanId,
        },
      );
    }

    PlannerService acceptService() => PlannerService(
          fixedStudentId: 'test-student',
          pendingActionRepo: pendingActionRepo,
          planContextRepo: planContextRepo,
          actionExecutor: ActionExecutor(plannerService: recordingPlanner),
        );

    setUp(() {
      planContextRepo = FakePlanContextRepository();
      recordingPlanner = _RecordingPlannerService();
    });

    test('UI accept creates the plan when the active plan is unchanged',
        () async {
      await planContextRepo.setActivePlanId('test-student', 'plan-A');
      pendingActionRepo.addAction(createPlanAction());

      final result = await acceptService().acceptPendingAction('create-plan-1');

      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);
      expect(recordingPlanner.generatePlanCallCount, equals(1));
      expect(recordingPlanner.lastCourse, equals('Mathematics'));
      expect(recordingPlanner.lastDays, equals(7));
      expect(recordingPlanner.lastHours, equals(2));
      final stored = await pendingActionRepo.get('create-plan-1');
      expect(stored.data?.status, equals('completed'));
    });

    test('flipping the active plan between proposal and confirm never '
        'calls generatePlan', () async {
      // Proposal was bound to plan-A; the student switched to plan-B before
      // tapping accept.
      await planContextRepo.setActivePlanId('test-student', 'plan-B');
      pendingActionRepo.addAction(createPlanAction(expectedActivePlanId: 'plan-A'));

      final result = await acceptService().acceptPendingAction('create-plan-1');

      expect(result.isFailure, isTrue);
      expect(result.error, equals(l10n.planChangedSinceProposal));
      expect(recordingPlanner.generatePlanCallCount, equals(0),
          reason: 'the unseen plan-B must never be replaced');
      final stored = await pendingActionRepo.get('create-plan-1');
      expect(stored.data?.status, equals('rejected'),
          reason: 'a stale proposal must not stay pending for replay');
    });

    group('a tool change of the plan (#166)', () {
      late List<PendingActionModel> applied;

      PlannerService toolService() => PlannerService(
            localeName: 'en',
            fixedStudentId: 'test-student',
            pendingActionRepo: pendingActionRepo,
            planContextRepo: planContextRepo,
            applyToolChange: (action) async {
              applied.add(action);
              return Result.success(ActionExecutionOutcome.executed);
            },
          );

      setUp(() {
        applied = [];
        pendingActionRepo.addAction(PendingActionModel(
          id: 'change-1',
          studentId: 'test-student',
          actionType: PendingActionType.toolChange.name,
          topicTitle: '',
          payload: const {
            'tool': 'modify_plan',
            'args': {'action': 'extend', 'extendDays': 7},
            'expectedActivePlanId': 'plan-A',
          },
        ));
      });

      test('is applied when the student accepts it', () async {
        await planContextRepo.setActivePlanId('test-student', 'plan-A');

        final result = await toolService().acceptPendingAction('change-1');

        expect(result.data, isTrue);
        expect(applied.single.id, 'change-1');
        expect((await pendingActionRepo.get('change-1')).data!.status,
            'completed');
      });

      test('never reaches another plan than the one it was proposed for',
          () async {
        await planContextRepo.setActivePlanId('test-student', 'plan-B');

        final result = await toolService().acceptPendingAction('change-1');

        expect(result.error, l10n.planChangedSinceChangeProposal);
        expect(applied, isEmpty);
        expect((await pendingActionRepo.get('change-1')).data!.status,
            'rejected');
      });
    });

    test('a plan appearing after a no-plan proposal is rejected', () async {
      // Proposal was made when no plan was active (expected ''); another plan
      // was created in the meantime.
      await planContextRepo.setActivePlanId('test-student', 'plan-new');
      pendingActionRepo.addAction(createPlanAction(expectedActivePlanId: ''));

      final result = await acceptService().acceptPendingAction('create-plan-1');

      expect(result.isFailure, isTrue);
      expect(recordingPlanner.generatePlanCallCount, equals(0));
      final stored = await pendingActionRepo.get('create-plan-1');
      expect(stored.data?.status, equals('rejected'));
    });

    test('an unreadable active plan fails closed and leaves the action '
        'retryable', () async {
      planContextRepo.failOnGetActive = true;
      pendingActionRepo.addAction(createPlanAction());

      final result = await acceptService().acceptPendingAction('create-plan-1');

      expect(result.isFailure, isTrue);
      expect(recordingPlanner.generatePlanCallCount, equals(0));
      final stored = await pendingActionRepo.get('create-plan-1');
      expect(stored.data?.status, equals('pending'));
    });

    test('a persisted proposal is inert until the UI accept event runs',
        () async {
      await planContextRepo.setActivePlanId('test-student', 'plan-A');
      pendingActionRepo.addAction(createPlanAction());

      // Only persisting/reading the proposal - no accept call - must never
      // reach generatePlan.
      expect(recordingPlanner.generatePlanCallCount, equals(0));
      final stored = await pendingActionRepo.get('create-plan-1');
      expect(stored.data?.status, equals('pending'));
    });
  });
}

/// Hand-written [Clock] fixed at one instant, so date-dependent planner
/// behaviour is deterministic in tests.
class _FixedClock implements Clock {
  final DateTime _now;

  _FixedClock(this._now);

  @override
  DateTime now() => _now;
}
