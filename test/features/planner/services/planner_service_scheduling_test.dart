import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'planner_service_test_helpers.dart';

/// Clock that always reports [fixed], for pinning scheduled/missed
/// classification (#358).
class _FixedClock implements Clock {
  final DateTime _fixed;
  _FixedClock(this._fixed);

  @override
  DateTime now() => _fixed;
}

/// Notification service whose OS pending list cannot be read, used to
/// verify reconciliation propagates (instead of masking) the failure.
class _FailingPendingNotificationService extends NotificationService {
  @override
  Future<Result<Set<int>>> pendingNotificationIds() async =>
      Result.failure('simulated pending read failure');
}

void main() {
  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('planner_service_sched_test_').path;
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
    topicRepo = FakeTopicRepository();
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

  group('scheduleLesson', () {
    test('schedules a lesson successfully', () async {
      final success = await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
        durationMinutes: 30,
      );

      expect(success.data, isTrue);
    });

    test('scheduled lesson appears in getScheduledLessons', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
        durationMinutes: 30,
      );

      final lessons = (await service.getScheduledLessons()).data!;
      expect(lessons, hasLength(1));
      expect(lessons.first.topicId, 'topic-1');
      expect(lessons.first.status, SessionStatus.planned);
    });

    test('returns failure when sessionRepo.save throws', () async {
      sessionRepo.throwOnSave = true;
      final result = await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now(),
      );
      expect(result.isFailure, isTrue);
    });

    test('returns failure (with the save reason) when the session save '
        'returns failure', () async {
      sessionRepo.returnFailureOnSave = true;
      final result = await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now(),
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('save session failure'));
      expect(result.data, isNull);
    });
  });

  group('daily cap gate (#814)', () {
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

    Future<void> seedPlannedLesson(DateTime day, int minutes,
        {String student = 'test-student'}) async {
      final seeded = Session(
        id: 'already-booked-$minutes',
        studentId: student,
        subjectId: 'sub_physics',
        topicId: 'topic-seeded',
        type: SessionType.tutoring,
        startTime: day,
        plannedDurationMinutes: minutes,
        completed: false,
        tutorMetadata: const TutorMetadata(topicTitle: 'Seeded'),
      );
      await sessionRepo.save(seeded.id, seeded);
    }

    test('another profile cannot block a slot or exhaust the cap', () async {
      final day = DateTime.now().add(const Duration(days: 2));
      final start = DateTime(day.year, day.month, day.day, 10);
      await seedPlannedLesson(start, 60, student: 'other');
      final planner = cappedService(60);
      final result = await planner.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: start,
        durationMinutes: 30,
      );
      expect(result.isSuccess, isTrue, reason: result.error);
      final conflict = await planner.hasSchedulingConflict(
        startTime: start,
        durationMinutes: 30,
      );
      expect(conflict.data, isTrue);
    });

    test('booking past the daily cap is blocked and books nothing', () async {
      final day = DateTime.now().add(const Duration(days: 2));
      final dayStart = DateTime(day.year, day.month, day.day, 9);
      await seedPlannedLesson(dayStart, 40);

      final result = await cappedService(60).scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: dayStart.add(const Duration(hours: 2)),
        durationMinutes: 30,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('daily study cap'));
      final all = (await sessionRepo.getAll()).data!;
      expect(all, hasLength(1));
      expect(all.single.id, 'already-booked-40');
    });

    test('booking exactly up to the daily cap succeeds', () async {
      final day = DateTime.now().add(const Duration(days: 2));
      final dayStart = DateTime(day.year, day.month, day.day, 9);
      await seedPlannedLesson(dayStart, 40);

      final result = await cappedService(60).scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: dayStart.add(const Duration(hours: 2)),
        durationMinutes: 20,
      );

      expect(result.data, isTrue);
      expect((await sessionRepo.getAll()).data, hasLength(2));
    });

    test('cap 0 disables the gate (booking past any total succeeds)',
        () async {
      final day = DateTime.now().add(const Duration(days: 2));
      final dayStart = DateTime(day.year, day.month, day.day, 9);
      await seedPlannedLesson(dayStart, 40);

      final result = await cappedService(0).scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: dayStart.add(const Duration(hours: 2)),
        durationMinutes: 480,
      );

      expect(result.data, isTrue);
      expect((await sessionRepo.getAll()).data, hasLength(2));
    });

    test('rescheduling past the daily cap is blocked and keeps the old slot',
        () async {
      final day = DateTime.now().add(const Duration(days: 2));
      final dayStart = DateTime(day.year, day.month, day.day, 9);
      await seedPlannedLesson(dayStart, 40);
      final original = DateTime.now().add(const Duration(days: 5));
      final movable = Session(
        id: 'movable-1',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-movable',
        type: SessionType.tutoring,
        startTime: original,
        plannedDurationMinutes: 30,
        completed: false,
        tutorMetadata: const TutorMetadata(topicTitle: 'Movable'),
      );
      await sessionRepo.save(movable.id, movable);

      final result = await cappedService(60).rescheduleLesson(
        sessionId: 'movable-1',
        newStartTime: dayStart.add(const Duration(hours: 3)),
        durationMinutes: 30,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('daily study cap'));
      final stored = (await sessionRepo.get('movable-1')).data!;
      expect(stored.startTime, original);
    });

    test('a failed session read blocks booking (cap gate fails closed, '
        '#2048) and writes no session', () async {
      sessionRepo.returnFailureOnGetAll = true;
      final result = await cappedService(60).scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
        durationMinutes: 30,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('get all failure'));
      sessionRepo.returnFailureOnGetAll = false;
      expect((await sessionRepo.getAll()).data, isEmpty,
          reason: 'an unreadable day must never be booked as empty');
    });

    test('a failed session read blocks rescheduling (cap gate fails '
        'closed, #2048) and keeps the old slot', () async {
      final original = DateTime.now().add(const Duration(days: 5));
      final movable = Session(
        id: 'movable-read-fail',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-movable',
        type: SessionType.tutoring,
        startTime: original,
        plannedDurationMinutes: 30,
        completed: false,
        tutorMetadata: const TutorMetadata(topicTitle: 'Movable'),
      );
      await sessionRepo.save(movable.id, movable);
      sessionRepo.returnFailureOnGetAll = true;

      final result = await cappedService(60).rescheduleLesson(
        sessionId: 'movable-read-fail',
        newStartTime: DateTime.now().add(const Duration(days: 2)),
        durationMinutes: 30,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('get all failure'));
      sessionRepo.returnFailureOnGetAll = false;
      final stored = (await sessionRepo.get('movable-read-fail')).data!;
      expect(stored.startTime, original);
    });
  });

  group('cancelLesson', () {
    test('cancels a scheduled lesson', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
        durationMinutes: 30,
      );

      final lessons = (await service.getScheduledLessons()).data!;
      final cancelled = await service.cancelLesson(lessons.first.id);

      expect(cancelled.data, isTrue);

      final remainingLessons = (await service.getScheduledLessons()).data!;
      expect(remainingLessons.where((l) => l.status == SessionStatus.planned), isEmpty);

      // #351: cancellation persists an explicit cancelled status so
      // the canonical streak rule can exclude it (the completed bool
      // alone must not mark it as study).
      final stored = (await service.getSession(lessons.first.id)).data;
      expect(stored?.status, SessionStatus.cancelled);
    });

    test('returns false when session does not exist', () async {
      final result = await service.cancelLesson('nonexistent-session');
      expect(result.data, isFalse);
      expect(result.isSuccess, isTrue);
    });

    test('returns failure (not false) when reading the session fails', () async {
      sessionRepo.returnFailureOnGet = true;
      final result = await service.cancelLesson('some-session');
      expect(result.isFailure, isTrue);
      expect(result.error, isNotNull);
    });

    test('returns failure (not false) when saving the cancellation fails',
        () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final lessons = (await service.getScheduledLessons()).data!;
      sessionRepo.returnFailureOnSave = true;
      final result = await service.cancelLesson(lessons.first.id);
      expect(result.isFailure, isTrue);
      expect(result.error, isNotNull);
    });

    test('returns failure when get throws', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      sessionRepo.throwOnGet = true;
      final result = await service.cancelLesson('nonexistent');
      expect(result.isFailure, isTrue);
    });

    test('returns failure when save throws', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final lessons = (await service.getScheduledLessons()).data!;
      sessionRepo.throwOnSave = true;
      final result = await service.cancelLesson(lessons.first.id);
      expect(result.isFailure, isTrue);
    });
  });

  group('rescheduleLesson', () {
    test('reschedules a lesson successfully', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );

      final lessons = (await service.getScheduledLessons()).data!;
      expect(lessons, hasLength(1));

      final newTime = DateTime.now().add(const Duration(days: 3));
      final success = await service.rescheduleLesson(
        sessionId: lessons.first.id,
        newStartTime: newTime,
        durationMinutes: 45,
      );

      expect(success.data, isTrue);

      final updatedLessons = (await service.getScheduledLessons()).data!;
      expect(updatedLessons.first.startTime, newTime);
    });

    test('returns false when session does not exist', () async {
      final result = await service.rescheduleLesson(
        sessionId: 'nonexistent',
        newStartTime: DateTime.now(),
        durationMinutes: 30,
      );
      expect(result.data, isFalse);
      expect(result.isSuccess, isTrue);
    });

    test('returns failure (not false) when reading the session fails', () async {
      sessionRepo.returnFailureOnGet = true;
      final result = await service.rescheduleLesson(
        sessionId: 'some-session',
        newStartTime: DateTime.now().add(const Duration(days: 2)),
        durationMinutes: 30,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, isNotNull);
    });

    test('returns failure (not false) when saving the reschedule fails',
        () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final lessons = (await service.getScheduledLessons()).data!;
      sessionRepo.returnFailureOnSave = true;
      final result = await service.rescheduleLesson(
        sessionId: lessons.first.id,
        newStartTime: DateTime.now().add(const Duration(days: 3)),
        durationMinutes: 30,
      );
      expect(result.isFailure, isTrue);
      expect(result.error, isNotNull);
    });

    test('refuses when the session start changed since the proposal',
        () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final stored = (await service.getScheduledLessons()).data!.first;
      final result = await service.rescheduleLesson(
        sessionId: stored.id,
        newStartTime: DateTime.now().add(const Duration(days: 3)),
        durationMinutes: 45,
        expectedStartTime:
            stored.startTime.subtract(const Duration(hours: 1)),
      );
      expect(result.isFailure, isTrue);
      final after = (await sessionRepo.get(stored.id)).data!;
      expect(after.startTime, stored.startTime,
          reason: 'a stale proposal must never move the session');
    });

    test('refuses a completed session', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final stored = (await sessionRepo.get(
              (await service.getScheduledLessons()).data!.first.id))
          .data!;
      await sessionRepo.save(
        stored.id,
        stored.copyWith(completed: true, status: SessionStatus.completed),
      );
      final result = await service.rescheduleLesson(
        sessionId: stored.id,
        newStartTime: DateTime.now().add(const Duration(days: 3)),
        durationMinutes: 45,
      );
      expect(result.isFailure, isTrue);
      final after = (await sessionRepo.get(stored.id)).data!;
      expect(after.startTime, stored.startTime);
    });

    test('refuses a cancelled session', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final stored = (await sessionRepo.get(
              (await service.getScheduledLessons()).data!.first.id))
          .data!;
      await sessionRepo.save(
        stored.id,
        stored.copyWith(
          completed: false,
          status: SessionStatus.cancelled,
        ),
      );
      final result = await service.rescheduleLesson(
        sessionId: stored.id,
        newStartTime: DateTime.now().add(const Duration(days: 3)),
        durationMinutes: 45,
      );
      expect(result.isFailure, isTrue);
      final after = (await sessionRepo.get(stored.id)).data!;
      expect(after.startTime, stored.startTime);
    });

    test('matching expected start still reschedules (idempotent retry)',
        () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final stored = (await service.getScheduledLessons()).data!.first;
      final newTime = DateTime.now().add(const Duration(days: 3));
      final result = await service.rescheduleLesson(
        sessionId: stored.id,
        newStartTime: newTime,
        durationMinutes: 45,
        expectedStartTime: stored.startTime,
      );
      expect(result.data, isTrue);
      final after = (await sessionRepo.get(stored.id)).data!;
      expect(after.startTime, newTime);
    });

    test('returns failure when get session throws', () async {
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final lessons = (await service.getScheduledLessons()).data!;
      sessionRepo.throwOnGet = true;
      final result = await service.rescheduleLesson(
        sessionId: lessons.first.id,
        newStartTime: DateTime.now(),
        durationMinutes: 30,
      );
      expect(result.isFailure, isTrue);
    });
  });

  group('acceptPendingAction stale reschedule (#3834)', () {
    late DateTime originalStart;
    late PendingActionModel action;

    Future<void> seedReschedule({
      Duration sessionStartShift = Duration.zero,
      bool completed = false,
      SessionStatus status = SessionStatus.planned,
      bool saveSession = true,
    }) async {
      originalStart = DateTime.now().add(const Duration(days: 1));
      final session = Session(
        id: 'sess-3834',
        studentId: 'test-student',
        startTime: originalStart.add(sessionStartShift),
        completed: completed,
        status: status,
      );
      if (saveSession) await sessionRepo.save(session.id, session);
      action = PendingActionModel(
        id: 'resched_sess-3834',
        studentId: 'test-student',
        actionType: PendingActionType.reschedule.name,
        topicTitle: 'Kinematics',
        sessionId: session.id,
        payload: {
          'sessionId': session.id,
          'topicId': 'topic-1',
          'subjectId': 'sub_physics',
          'scheduledTime': DateTime.now()
              .add(const Duration(days: 2))
              .toIso8601String(),
          'durationMinutes': 30,
          'originalSessionStart': originalStart.toIso8601String(),
        },
      );
      pendingActionRepo.addAction(action);
    }

    test('moved session: accept rejects the action instead of leaving it '
        'pending forever', () async {
      await seedReschedule(
        sessionStartShift: const Duration(hours: 2),
      );

      final result = await service.acceptPendingAction(action.id);

      expect(result.isFailure, isTrue);
      expect(result.error, l10n.rescheduleChangedSinceProposal);
      final after = (await pendingActionRepo.get(action.id)).data!;
      expect(after.status, 'rejected');
      expect(after.status, isNot('pending'));
    });

    test('completed session: accept rejects the action', () async {
      await seedReschedule(
        completed: true,
        status: SessionStatus.completed,
      );

      final result = await service.acceptPendingAction(action.id);

      expect(result.isFailure, isTrue);
      expect((await pendingActionRepo.get(action.id)).data!.status, 'rejected');
    });

    test('cancelled session: accept rejects the action', () async {
      await seedReschedule(status: SessionStatus.cancelled);

      final result = await service.acceptPendingAction(action.id);

      expect(result.isFailure, isTrue);
      expect((await pendingActionRepo.get(action.id)).data!.status, 'rejected');
    });

    test('missing session: accept rejects the action', () async {
      await seedReschedule(saveSession: false);

      final result = await service.acceptPendingAction(action.id);

      expect(result.isFailure, isTrue);
      expect(result.error, l10n.mentorRescheduleNotFound);
      expect((await pendingActionRepo.get(action.id)).data!.status, 'rejected');
    });

    test('session read failure: accept keeps the action pending for retry',
        () async {
      await seedReschedule();
      sessionRepo.returnFailureOnGet = true;

      final result = await service.acceptPendingAction(action.id);

      expect(result.isFailure, isTrue);
      expect((await pendingActionRepo.get(action.id)).data!.status, 'pending');
    });

    test('matching session start: accept still executes the reschedule',
        () async {
      await seedReschedule();
      final target =
          DateTime.parse(action.payload['scheduledTime'] as String);

      final result = await service.acceptPendingAction(action.id);

      expect(result.data, isTrue);
      expect((await pendingActionRepo.get(action.id)).data!.status, 'completed');
      expect((await sessionRepo.get('sess-3834')).data!.startTime, target);
    });
  });

  group('getScheduledLessons edge cases', () {
    test('returns failure list when getAll throws', () async {
      sessionRepo.throwOnGetAll = true;
      final lessons = await service.getScheduledLessons();
      expect(lessons.isFailure, isTrue);
    });

    test('returns failure when getAll returns failure', () async {
      // #525: same honesty rule as getMissedLessons.
      sessionRepo.returnFailureOnGetAll = true;
      final lessons = await service.getScheduledLessons();
      expect(lessons.isFailure, isTrue);
    });

    test('filters out completed sessions', () async {
      final now = DateTime.now();
      final sessionRepo2 = FakeSessionRepository();
      final sess0 = Session(
        id: 'completed-1',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-1',
        startTime: now.add(const Duration(hours: 1)),
        completed: true,
        type: SessionType.tutoring,
        status: SessionStatus.completed,
        tutorMetadata: TutorMetadata(topicTitle: 'Kinematics'),
      );
      await sessionRepo2.save(sess0.id, sess0);
      final sess1 = Session(
        id: 'planned-1',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-2',
        startTime: now.add(const Duration(hours: 2)),
        type: SessionType.tutoring,
        status: SessionStatus.planned,
        tutorMetadata: TutorMetadata(topicTitle: 'Vectors'),
      );
      await sessionRepo2.save(sess1.id, sess1);

      final service2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );

      final lessons = (await service2.getScheduledLessons()).data!;
      expect(lessons, hasLength(1));
      expect(lessons.first.id, 'planned-1');
    });

    test('what a student does on their own is no lesson', () async {
      final now = DateTime.now();
      final sessions = FakeSessionRepository();
      for (final type in SessionType.values) {
        for (final (time, start) in [
          ('soon', now.add(const Duration(hours: 1))),
          ('missed', now.subtract(const Duration(days: 1))),
        ]) {
          final session = Session(
            id: '${type.name}-$time',
            studentId: 'test-student',
            subjectId: 'sub_physics',
            topicId: 'topic-1',
            startTime: start,
            type: type,
            status: SessionStatus.planned,
          );
          await sessions.save(session.id, session);
        }
      }
      // Practice that was begun, not booked.
      final begun = Session(
        id: 'practice-begun',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-1',
        startTime: now,
        type: SessionType.practice,
        status: SessionStatus.inProgress,
      );
      await sessions.save(begun.id, begun);
      final service2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessions,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );

      final lessons = [
        for (final type in SessionType.values)
          if (type != SessionType.focus) type.name,
      ];
      expect(
        (await service2.getScheduledLessons()).data!.map((s) => s.id),
        unorderedEquals([for (final name in lessons) '$name-soon']),
      );
      expect(
        (await service2.getMissedLessons()).data!.map((s) => s.id),
        unorderedEquals([for (final name in lessons) '$name-missed']),
      );
    });

    test('filters out sessions with endTime', () async {
      final now = DateTime.now();
      final sessionRepo2 = FakeSessionRepository();
      final sess2 = Session(
        id: 'ended-1',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-1',
        startTime: now.subtract(const Duration(hours: 2)),
        endTime: now.subtract(const Duration(hours: 1)),
        completed: false,
        type: SessionType.tutoring,
        status: SessionStatus.planned,
        tutorMetadata: TutorMetadata(topicTitle: 'Kinematics'),
      );
      await sessionRepo2.save(sess2.id, sess2);
      final sess3 = Session(
        id: 'planned-2',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-2',
        startTime: now.add(const Duration(hours: 2)),
        type: SessionType.tutoring,
        status: SessionStatus.planned,
        tutorMetadata: TutorMetadata(topicTitle: 'Vectors'),
      );
      await sessionRepo2.save(sess3.id, sess3);

      final service2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );

      final lessons = (await service2.getScheduledLessons()).data!;
      expect(lessons, hasLength(1));
      expect(lessons.first.id, 'planned-2');
    });
  });

  group('scheduleLesson with lessonAgentService', () {
    late PlannerService svcWithAgent;
    late FakeSessionRepository sessionRepo2;
    late FakeAdherenceRepo fakeAdherenceRepo;

    setUp(() {
      sessionRepo2 = FakeSessionRepository();
      fakeAdherenceRepo = FakeAdherenceRepo();
    });

    test('generates lesson when lessonAgentService is provided and returns lesson', () async {
      final lesson = Lesson(
        id: 'lesson-1',
        subjectId: 'sub_physics',
        title: 'Kinematics Lesson',
        topicId: 'topic-1',
        createdAt: DateTime.now(),
      );
      svcWithAgent = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.success(lesson)),
      );
      final result = await svcWithAgent.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.data, isTrue);
      final saved = (await sessionRepo2.getAll()).data!;
      expect(saved, hasLength(1));
      expect(saved.first.lessonIds, contains('lesson-1'));
      expect(saved.first.lessonReady, isTrue);
    });

    test('sets lessonReady to false when lessonAgentService returns null', () async {
      svcWithAgent = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.failure('generation failed')),
      );
      final result = await svcWithAgent.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.data, isTrue);
      final saved = (await sessionRepo2.getAll()).data!;
      expect(saved, hasLength(1));
      expect(saved.first.lessonReady, isFalse);
    });

    test('sets lessonReady to false when lessonAgentService throws', () async {
      svcWithAgent = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.failure('gen failed')),
      );
      final result = await svcWithAgent.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.data, isTrue);
      final saved = (await sessionRepo2.getAll()).data!;
      expect(saved, hasLength(1));
      expect(saved.first.lessonReady, isFalse);
    });

    test('does not call lessonAgentService when topicId is empty', () async {
      bool agentCalled = false;
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async {
          agentCalled = true;
          return Result.failure('generation failed');
        }),
      );

      await svc.scheduleLesson(
        topicId: '',
        topicTitle: 'No Topic',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      expect(agentCalled, isFalse);
    });

    test('reports booked when the lesson-ready save fails (#1861)', () async {
      final lesson = Lesson(
        id: 'lesson-1',
        subjectId: 'sub_physics',
        title: 'Kinematics Lesson',
        topicId: 'topic-1',
        createdAt: DateTime.now(),
      );
      sessionRepo2.failSaveFromCall = 2;
      svcWithAgent = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.success(lesson)),
      );
      final result = await svcWithAgent.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      // The primary session save already landed, so the failed secondary
      // lesson-state write must not report the booking as failed (#1861):
      // a false here would restore the pending action and a retry would
      // book a second session.
      expect(result.data, isTrue);
      final saved = (await sessionRepo2.getAll()).data!;
      expect(saved, hasLength(1));
      expect(saved.first.lessonIds, isEmpty);
    });

    test('reports booked when the no-lesson state save fails (#1861)', () async {
      sessionRepo2.failSaveFromCall = 2;
      svcWithAgent = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.failure('generation failed')),
      );
      final result = await svcWithAgent.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.data, isTrue);
      expect((await sessionRepo2.getAll()).data, hasLength(1));
    });

    test('reports booked when the catch-path save fails after generation throws (#1861)', () async {
      sessionRepo2.failSaveFromCall = 2;
      svcWithAgent = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService(
          (s, t, tt, l, f) async => Result.failure('gen failed'),
        ),
      );
      final result = await svcWithAgent.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.data, isTrue);
      expect((await sessionRepo2.getAll()).data, hasLength(1));
    });

    test('accepting a pending schedule action whose secondary save fails '
        'completes it once and never books a duplicate (#1861)', () async {
      final lesson = Lesson(
        id: 'lesson-1',
        subjectId: 'sub_physics',
        title: 'Kinematics Lesson',
        topicId: 'topic-1',
        createdAt: DateTime.now(),
      );
      sessionRepo2.failSaveFromCall = 2;
      svcWithAgent = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        adherenceRepo: fakeAdherenceRepo,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.success(lesson)),
      );
      // Accepting a pending schedule re-validates its topic before booking.
      topicRepo.addTopic(Topic(
        id: 'topic-1',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
      pendingActionRepo.addAction(PendingActionModel(
        id: 'action-partial',
        studentId: 'test-student',
        actionType: 'schedule',
        status: 'pending',
        topicTitle: 'Kinematics',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'sub_physics',
          'scheduledTime':
              DateTime.now().add(const Duration(days: 1)).toIso8601String(),
          'durationMinutes': 30,
        },
      ));

      final accepted = await svcWithAgent.acceptPendingAction('action-partial');

      expect(accepted.data, isTrue);
      expect((await pendingActionRepo.get('action-partial')).data?.status,
          'completed',
          reason: 'a partially-failed booking must not restore the '
              'pending action for replay');
      expect((await sessionRepo2.getAll()).data, hasLength(1));

      final retried = await svcWithAgent.acceptPendingAction('action-partial');
      expect(retried.data, isFalse);
      expect((await sessionRepo2.getAll()).data, hasLength(1),
          reason: 'a retry after the partial failure must not create a '
              'second session');
    });
  });

  group('scheduleLesson defers lesson prep to IdleExecutor', () {
    late FakeSessionRepository repo;
    late RecordingIdleExecutor executor;

    setUp(() {
      repo = FakeSessionRepository();
      executor = RecordingIdleExecutor();
    });

    Lesson buildLesson() => Lesson(
      id: 'lesson-1',
      subjectId: 'sub_physics',
      title: 'Kinematics Lesson',
      topicId: 'topic-1',
      createdAt: DateTime.now(),
    );

    test('null lessonAgentService returns the not-configured failure map', () async {
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );
      final session = Session(
        id: 'session-null-agent',
        studentId: 'test-student',
        startTime: DateTime.now(),
        lessonReady: false,
      );
      await repo.save(session.id, session);

      final result = await svc.runLessonPrep(session, 'Kinematics');

      expect(result, {
        'success': false,
        'error': 'Lesson pre-generation is not configured',
      });
    });

    test('returns before generating and enqueues one lesson_prep task', () async {
      var generationCalls = 0;
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async {
          generationCalls++;
          return Result.success(buildLesson());
        }),
        idleExecutor: executor,
      );

      final result = await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );

      expect(result.data, isTrue);
      expect(generationCalls, 0, reason: 'booking must not block on generation');
      final saved = (await repo.getAll()).data!.single;
      expect(saved.lessonReady, isFalse);
      expect(executor.prepTasks, hasLength(1));
      final task = executor.prepTasks.single;
      expect(task.feature, 'lesson_prep');
      expect(task.taskType, 'lesson_prep');
      expect(task.requiresHeavy, isTrue);
      expect(task.subjectId, 'sub_physics');
      expect(task.jobId, saved.id);
      expect(task.estimatedInputTokens, greaterThan(0));
    });

    test('still reports booked when the not-ready prep-state save fails '
        'on the IdleExecutor path (#515)', () async {
      repo.failSaveFromCall = 2;
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        lessonAgentService: StubLessonAgentService(
          (s, t, tt, l, f) async => Result.success(buildLesson()),
        ),
        idleExecutor: executor,
      );

      final result = await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );

      // The session was persisted before the prep-state write failed, so
      // the booking must report success(true) and stay listed (#515).
      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);
      expect((await svc.getScheduledLessons()).data, hasLength(1));
      // Enqueue stays gated on the prep-state save that just failed.
      expect(executor.prepTasks, isEmpty);
    });

    test('enqueued task links the lesson and marks the session ready', () async {
      String? recordedFeature;
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async {
          recordedFeature = f;
          return Result.success(buildLesson());
        }),
        idleExecutor: executor,
      );

      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final result = await executor.prepTasks.single.run();

      expect(result['success'], isTrue);
      expect(recordedFeature, 'lesson_prep');
      final saved = (await repo.getAll()).data!.single;
      expect(saved.lessonIds, contains('lesson-1'));
      expect(saved.lessonReady, isTrue);
    });

    test('task reports failure and leaves session not ready when generation returns null', () async {
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.failure('generation failed')),
        idleExecutor: executor,
      );

      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final result = await executor.prepTasks.single.run();

      expect(result['success'], isFalse);
      final saved = (await repo.getAll()).data!.single;
      expect(saved.lessonIds, isEmpty);
      expect(saved.lessonReady, isFalse);
    });

    test('cancelled bookings do not consume prep tokens or get relinked', () async {
      var called = false;
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async {
          called = true;
          return Result.success(buildLesson());
        }),
        idleExecutor: executor,
      );
      await svc.scheduleLesson(
        topicId: 'topic-1', topicTitle: 'Kinematics', subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      await svc.cancelLesson((await repo.getAll()).data!.single.id);
      expect((await executor.prepTasks.single.run())['success'], isFalse);
      expect(called, isFalse);
      expect((await repo.getAll()).data!.single.lessonIds, isEmpty);
    });

    test('rejects empty topicId without saving a session', () async {
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async => Result.success(buildLesson())),
        idleExecutor: executor,
      );

      final result = await svc.scheduleLesson(
        topicId: '',
        topicTitle: 'No Topic',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );

      expect(result.isFailure, isTrue);
      expect(executor.prepTasks, isEmpty);
      expect((await repo.getAll()).data, isEmpty);
    });

    test('rejects empty subjectId without saving a session', () async {
      final result = await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: '',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );

      expect(result.isFailure, isTrue);
      expect((await sessionRepo.getAll()).data, isEmpty);
    });

    test('inline fallback stamps lesson_prep so tokens are not misclassified as live', () async {
      String? recordedFeature;
      final svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: repo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        lessonAgentService: StubLessonAgentService((s, t, tt, l, f) async {
          recordedFeature = f;
          return Result.success(buildLesson());
        }),
      );

      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );

      expect(recordedFeature, 'lesson_prep');
    });
  });

  group('hasSchedulingConflict', () {
    test('returns false with no sessions', () async {
      final conflict = await service.hasSchedulingConflict(
        startTime: DateTime.now(),
        durationMinutes: 30,
      );
      expect(conflict.data, isFalse);
    });

    test('returns true when sessions overlap', () async {
      final now = DateTime.now();
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: now,
        durationMinutes: 60,
      );
      final conflict = await service.hasSchedulingConflict(
        startTime: now.add(const Duration(minutes: 30)),
        durationMinutes: 30,
      );
      expect(conflict.data, isTrue);
    });

    test('returns false when excludeSessionId matches overlapping session', () async {
      final now = DateTime.now();
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: now,
        durationMinutes: 60,
      );
      final lessons = (await service.getScheduledLessons()).data!;
      final conflict = await service.hasSchedulingConflict(
        startTime: now.add(const Duration(minutes: 30)),
        durationMinutes: 30,
        excludeSessionId: lessons.first.id,
      );
      expect(conflict.data, isFalse);
    });

    test('returns false with completed sessions', () async {
      final now = DateTime.now();
      final sessionRepo2 = FakeSessionRepository();
      final existingSession = Session(
        id: 'completed-session',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-1',
        startTime: now,
        plannedDurationMinutes: 60,
        completed: true,
        type: SessionType.tutoring,
        status: SessionStatus.completed,
        tutorMetadata: TutorMetadata(topicTitle: 'Kinematics'),
      );
      await sessionRepo2.save(existingSession.id, existingSession);

      final service2 = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );

      final conflict = await service2.hasSchedulingConflict(
        startTime: now.add(const Duration(minutes: 30)),
        durationMinutes: 30,
      );
      expect(conflict.data, isFalse);
    });

    test('returns failure when getAll returns failure (#2033/#2048)', () async {
      sessionRepo.returnFailureOnGetAll = true;
      final conflict = await service.hasSchedulingConflict(
        startTime: DateTime.now(),
        durationMinutes: 30,
      );
      expect(conflict.isFailure, isTrue);
      expect(conflict.error, contains('get all failure'));
      expect(conflict.data, isNull,
          reason: 'a failed read must never be reported as "no conflict"');
    });

    test('returns failure when getAll throws', () async {
      sessionRepo.throwOnGetAll = true;
      final conflict = await service.hasSchedulingConflict(
        startTime: DateTime.now(),
        durationMinutes: 30,
      );
      expect(conflict.isFailure, isTrue);
    });
  });

  group('getSession', () {
    test('returns the stored session', () async {
      await sessionRepo.save(
        's-1',
        Session(
          id: 's-1',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: DateTime.now().add(const Duration(days: 1)),
          plannedDurationMinutes: 30,
        ),
      );
      final result = await service.getSession('s-1');
      expect(result.isSuccess, isTrue);
      expect(result.data?.id, 's-1');
    });

    test('returns null for a missing session', () async {
      final result = await service.getSession('missing');
      expect(result.isSuccess, isTrue);
      expect(result.data, isNull);
    });
  });

  group('acceptPendingAction', () {
    setUp(() {
      // Master's accept path re-validates the topic before booking.
      topicRepo.addTopic(Topic(
        id: 'topic-1',
        subjectId: 'sub_physics',
        title: 'Kinematics',
        description: '',
        syllabusText: '',
      ));
    });

    PendingActionModel scheduleAction(String id) => PendingActionModel(
          id: id,
          studentId: 'test-student',
          actionType: PendingActionType.schedule.name,
          topicTitle: 'Kinematics',
          payload: {
            'topicId': 'topic-1',
            'subjectId': 'sub_physics',
            'scheduledTime':
                DateTime.now().add(const Duration(days: 1)).toIso8601String(),
          },
        );

    test('executes once and marks completed', () async {
      pendingActionRepo.addAction(scheduleAction('a-1'));
      final result = await service.acceptPendingAction('a-1');
      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);
      expect((await pendingActionRepo.get('a-1')).data?.status, 'completed');
      expect((await sessionRepo.getAll()).data, hasLength(1));
    });

    test('two rapid accepts create at most one session', () async {
      pendingActionRepo.addAction(scheduleAction('a-2'));
      final results = await Future.wait([
        service.acceptPendingAction('a-2'),
        service.acceptPendingAction('a-2'),
      ]);
      final successes =
          results.where((r) => r.isSuccess && (r.data ?? false)).length;
      expect(successes, 1);
      expect((await sessionRepo.getAll()).data, hasLength(1));
      expect((await pendingActionRepo.get('a-2')).data?.status, 'completed');
    });

    test('ignores an already-handled action', () async {
      pendingActionRepo.addAction(
        scheduleAction('a-3').copyWith(status: 'completed'),
      );
      final result = await service.acceptPendingAction('a-3');
      expect(result.isSuccess, isTrue);
      expect(result.data, isFalse);
      expect((await sessionRepo.getAll()).data, isEmpty);
    });

    test('returns success(false) for a missing action', () async {
      final result = await service.acceptPendingAction('missing');
      expect(result.isSuccess, isTrue);
      expect(result.data, isFalse);
    });

    test('failed execution leaves the action retryable', () async {
      pendingActionRepo.addAction(
        PendingActionModel(
          id: 'a-4',
          studentId: 'test-student',
          actionType: 'unknown-type',
          topicTitle: 'Kinematics',
        ),
      );
      final result = await service.acceptPendingAction('a-4');
      expect(result.isFailure, isTrue);
      expect((await pendingActionRepo.get('a-4')).data?.status, 'pending');
    });

    test('a reschedule refused before the move releases the claim for a retry',
        () async {
      final originalTime = DateTime.now().add(const Duration(days: 1));
      await sessionRepo.save(
        'sess-capped',
        Session(
          id: 'sess-capped',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: originalTime,
          status: SessionStatus.planned,
        ),
      );
      final target = DateTime.now().add(const Duration(days: 5));
      pendingActionRepo.addAction(PendingActionModel(
        id: 'reschedule-capped',
        studentId: 'test-student',
        actionType: 'reschedule',
        sessionId: 'sess-capped',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'sub_physics',
          'scheduledTime': target.toIso8601String(),
          'durationMinutes': 45,
        },
      ));
      // The daily cap refuses the move before anything is saved.
      final cappedService = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        dailyCapMinutesProvider: () => 10,
      );

      final result = await cappedService.acceptPendingAction('reschedule-capped');

      expect(result.isFailure, isTrue);
      final stored = (await pendingActionRepo.get('reschedule-capped')).data!;
      expect(stored.status, 'pending',
          reason: 'nothing moved, so the claim may be retried');
      expect((await sessionRepo.get('sess-capped')).data!.startTime,
          originalTime);
    });
  });

  group('getMissedLessons', () {
    test('returns empty list when no sessions exist', () async {
      final missed = await service.getMissedLessons();
      expect(missed.data, isEmpty);
    });

    test('returns past uncompleted sessions as missed', () async {
      final now = DateTime.now();
      await service.scheduleLesson(
        topicId: 'topic-missed',
        topicTitle: 'Past Topic',
        subjectId: 'sub_physics',
        scheduledTime: now.subtract(const Duration(hours: 3)),
        durationMinutes: 30,
      );
      final missed = (await service.getMissedLessons()).data!;
      expect(missed, isNotEmpty);
      expect(missed.first.topicId, 'topic-missed');
    });

    test('excludes future sessions', () async {
      await service.scheduleLesson(
        topicId: 'topic-future',
        topicTitle: 'Future Topic',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
        durationMinutes: 30,
      );
      final missed = (await service.getMissedLessons()).data!;
      final futureMissed = missed.where((m) => m.topicId == 'topic-future');
      expect(futureMissed, isEmpty);
    });

    test('returns failure when getAll throws', () async {
      sessionRepo.throwOnGetAll = true;
      final missed = await service.getMissedLessons();
      expect(missed.isFailure, isTrue);
    });

    test('returns failure when getAll returns failure', () async {
      // #525: a read error is propagated, never reported as "no lessons".
      sessionRepo.returnFailureOnGetAll = true;
      final missed = await service.getMissedLessons();
      expect(missed.isFailure, isTrue);
    });

    test('returns missed lessons sorted by newest first', () async {
      final now = DateTime.now();
      final sessionRepo2 = FakeSessionRepository();
      final older = Session(
        id: 'older-missed', studentId: 'test-student',
        subjectId: 'sub_physics', topicId: 'topic-old',
        startTime: now.subtract(const Duration(hours: 5)),
        type: SessionType.tutoring,
        tutorMetadata: TutorMetadata(topicTitle: 'Old'),
      );
      final newer = Session(
        id: 'newer-missed', studentId: 'test-student',
        subjectId: 'sub_physics', topicId: 'topic-new',
        startTime: now.subtract(const Duration(hours: 3)),
        type: SessionType.tutoring,
        tutorMetadata: TutorMetadata(topicTitle: 'Newer'),
      );
      await sessionRepo2.save(older.id, older);
      await sessionRepo2.save(newer.id, newer);

      final svc2 = createPlannerService(
        repository: masteryRepo, topicRepository: topicRepo,
        planRepo: planRepo, roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo2,
        pendingActionRepo: pendingActionRepo, planOrchestrator: planOrchestrator,
      );
      final missed = (await svc2.getMissedLessons()).data!;
      expect(missed, hasLength(2));
      expect(missed.first.id, 'newer-missed');
    });
  });

  group('restoreBookedLessonForTutorSession', () {
    test('restores the booked in-progress row to planned so it is missed again',
        () async {
      final now = DateTime.now();
      final booked = Session(
        id: 'booked-crashed',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-crash',
        type: SessionType.tutoring,
        startTime: now.subtract(const Duration(hours: 2)),
        plannedDurationMinutes: 30,
        status: SessionStatus.inProgress,
        tutorSessionId: 'tutor-crashed',
      );
      await sessionRepo.save(booked.id, booked);

      final restored =
          await service.restoreBookedLessonForTutorSession('tutor-crashed');

      expect(restored.isSuccess, isTrue);
      expect(restored.data, 1);
      final stored = (await sessionRepo.get('booked-crashed')).data!;
      expect(stored.status, SessionStatus.planned);
      expect(stored.completed, isFalse);
      expect(stored.tutorSessionId, 'tutor-crashed');
      final missed = (await service.getMissedLessons()).data!;
      expect(missed.map((m) => m.id), contains('booked-crashed'));
    });

    test('clears an end time set by an earlier sweep', () async {
      final now = DateTime.now();
      await sessionRepo.save(
        'booked-cancelled',
        Session(
          id: 'booked-cancelled',
          studentId: 'test-student',
          type: SessionType.tutoring,
          startTime: now.subtract(const Duration(hours: 30)),
          plannedDurationMinutes: 30,
          status: SessionStatus.inProgress,
          endTime: now.subtract(const Duration(hours: 6)),
          tutorSessionId: 'tutor-old',
        ),
      );
      final restored =
          await service.restoreBookedLessonForTutorSession('tutor-old');
      expect(restored.data, 1);
      final stored = (await sessionRepo.get('booked-cancelled')).data!;
      expect(stored.endTime, isNull);
      expect(stored.status, SessionStatus.planned);
    });

    test('ignores rows of other tutor sessions and rows not in progress',
        () async {
      final now = DateTime.now();
      await sessionRepo.save(
        'other-tutor',
        Session(
          id: 'other-tutor',
          studentId: 'test-student',
          startTime: now,
          status: SessionStatus.inProgress,
          tutorSessionId: 'tutor-other',
        ),
      );
      await sessionRepo.save(
        'already-planned',
        Session(
          id: 'already-planned',
          studentId: 'test-student',
          startTime: now,
          status: SessionStatus.planned,
          tutorSessionId: 'tutor-mine',
        ),
      );
      final restored =
          await service.restoreBookedLessonForTutorSession('tutor-mine');
      expect(restored.data, 0);
      expect(
        (await sessionRepo.get('other-tutor')).data!.status,
        SessionStatus.inProgress,
      );
    });

    test('returns zero for an empty tutor session id', () async {
      final restored = await service.restoreBookedLessonForTutorSession('');
      expect(restored.isSuccess, isTrue);
      expect(restored.data, 0);
    });

    test('propagates a failed save instead of claiming the restore', () async {
      await sessionRepo.save(
        'booked-save-fail',
        Session(
          id: 'booked-save-fail',
          studentId: 'test-student',
          startTime: DateTime.now(),
          status: SessionStatus.inProgress,
          tutorSessionId: 'tutor-fail',
        ),
      );
      sessionRepo.returnFailureOnSave = true;
      final restored =
          await service.restoreBookedLessonForTutorSession('tutor-fail');
      expect(restored.isFailure, isTrue);
    });

    test('propagates a failed read instead of reporting nothing to restore',
        () async {
      sessionRepo.returnFailureOnGetAll = true;
      final restored =
          await service.restoreBookedLessonForTutorSession('tutor-any');
      expect(restored.isFailure, isTrue);
    });
  });

  group('dismissAllMissed', () {
    test('marks all missed lessons as cancelled, not completed (#2288)', () async {
      final now = DateTime.now();
      await service.scheduleLesson(
        topicId: 'dismiss-topic',
        topicTitle: 'Dismiss Me',
        subjectId: 'sub_physics',
        scheduledTime: now.subtract(const Duration(hours: 3)),
        durationMinutes: 30,
      );
      await service.dismissAllMissed();
      final missed = (await service.getMissedLessons()).data!;
      expect(missed.where((m) => m.topicId == 'dismiss-topic'), isEmpty);
      // #351: dismissal persists an explicit cancelled status.
      // #2288: it records a cancellation, never a completion, so it
      // cannot inflate today's completed count.
      final stored = (await sessionRepo.getAll()).data!
          .where((s) => s.topicId == 'dismiss-topic')
          .toList();
      expect(stored, hasLength(1));
      expect(stored.single.status, SessionStatus.cancelled);
      expect(stored.single.completed, isFalse);
    });

    test('completes when no missed lessons', () async {
      final result = await service.dismissAllMissed();
      expect(result.isSuccess, isTrue);
      // Nothing was scheduled, so nothing was cancelled or written.
      expect((await sessionRepo.getAll()).data, isEmpty);
    });

    test('returns failure (not success) when the missed read fails', () async {
      // #525: before the read failure was propagated, dismissAllMissed
      // reported success without dismissing anything.
      sessionRepo.returnFailureOnGetAll = true;
      final result = await service.dismissAllMissed();
      expect(result.isFailure, isTrue);
    });

    test('returns failure when a save returns Result.failure', () async {
      final now = DateTime.now();
      await service.scheduleLesson(
        topicId: 'dismiss-fail-topic',
        topicTitle: 'Dismiss Fail',
        subjectId: 'sub_physics',
        scheduledTime: now.subtract(const Duration(hours: 3)),
        durationMinutes: 30,
      );
      sessionRepo.returnFailureOnSave = true;
      final result = await service.dismissAllMissed();
      expect(result.isFailure, isTrue);
      final missed = (await service.getMissedLessons()).data!;
      expect(missed.where((m) => m.topicId == 'dismiss-fail-topic'), isNotEmpty);
    });
  });

  group('dismissMissed', () {
    /// Schedules one past lesson through the service and returns its id.
    Future<String> scheduleMissed(String topicId, {int hoursAgo = 3}) async {
      await service.scheduleLesson(
        topicId: topicId,
        topicTitle: 'Single $topicId',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().subtract(Duration(hours: hoursAgo)),
        durationMinutes: 30,
      );
      final missed = (await service.getMissedLessons()).data!;
      return missed.firstWhere((m) => m.topicId == topicId).id;
    }

    test('dismisses only the target and persists cancelled (#368)',
        () async {
      final targetId = await scheduleMissed('dismiss-one');
      final otherId = await scheduleMissed('dismiss-other', hoursAgo: 6);

      final result = await service.dismissMissed(targetId);
      expect(result.isSuccess, isTrue);

      final missed = (await service.getMissedLessons()).data!;
      expect(missed.where((m) => m.id == targetId), isEmpty);
      expect(missed.where((m) => m.id == otherId), isNotEmpty);

      final stored = (await sessionRepo.getAll())
          .data!
          .firstWhere((s) => s.id == targetId);
      expect(stored.status, SessionStatus.cancelled);
      expect(stored.completed, isFalse,
          reason: 'dismissing records a cancellation, never a completion');
    });

    test('refuses a lesson that is still running', () async {
      final running = Session(
        id: 'running-lesson',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'running-topic',
        startTime: DateTime.now().subtract(const Duration(minutes: 5)),
        plannedDurationMinutes: 60,
      );
      await sessionRepo.save(running.id, running);

      final result = await service.dismissMissed(running.id);
      expect(result.isFailure, isTrue);

      final stored = (await sessionRepo.getAll())
          .data!
          .firstWhere((s) => s.id == running.id);
      expect(stored.status, isNot(SessionStatus.cancelled));
    });

    test('refuses a lesson that is not missed yet', () async {
      final future = Session(
        id: 'future-lesson',
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'future-topic',
        startTime: DateTime.now().add(const Duration(days: 1)),
      );
      await sessionRepo.save(future.id, future);

      final result = await service.dismissMissed(future.id);
      expect(result.isFailure, isTrue);
    });

    test('returns failure for an unknown session id', () async {
      final result = await service.dismissMissed('does-not-exist');
      expect(result.isFailure, isTrue);
    });

    test('returns failure when the session read fails', () async {
      sessionRepo.returnFailureOnGet = true;
      final result = await service.dismissMissed('any-id');
      expect(result.isFailure, isTrue);
    });

    test('returns failure when the save fails, keeping it missed', () async {
      final targetId = await scheduleMissed('dismiss-save-fail');
      sessionRepo.returnFailureOnSave = true;

      final result = await service.dismissMissed(targetId);
      expect(result.isFailure, isTrue);

      final missed = (await service.getMissedLessons()).data!;
      expect(missed.where((m) => m.id == targetId), isNotEmpty);
    });
  });

  group('lesson reminder OS scheduling', () {
    late RecordingNotificationService notifService;
    late FakeSessionRepository sessionRepo;
    late PlannerService svc;
    late bool lessonRemindersEnabled;

    setUp(() {
      notifService = RecordingNotificationService();
      sessionRepo = FakeSessionRepository();
      lessonRemindersEnabled = true;
      svc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        notificationService: notifService,
        lessonRemindersEnabledProvider: () => lessonRemindersEnabled,
      );
    });

    test('scheduleLesson arms an OS reminder and sets reminderScheduled flag', () async {
      final futureTime = DateTime.now().add(const Duration(days: 1));

      final result = await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: futureTime,
        durationMinutes: 45,
      );

      expect(result.data, isTrue);

      // The OS reminder was armed with the correct lesson title and start.
      expect(notifService.scheduled, hasLength(1));
      expect(notifService.scheduled.single.lessonTitle, 'Kinematics');
      expect(notifService.scheduled.single.startTime, futureTime);

      // The persisted session has the reminderScheduled flag set.
      final saved = (await sessionRepo.getAll()).data!;
      expect(saved, hasLength(1));
      expect(saved.first.reminderScheduled, isTrue);
    });

    test('scheduleLesson does not arm a reminder for past lessons', () async {
      final pastTime = DateTime.now().subtract(const Duration(hours: 1));

      final result = await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Past Topic',
        subjectId: 'sub_physics',
        scheduledTime: pastTime,
        durationMinutes: 45,
      );

      expect(result.data, isTrue);
      // No OS reminder is armed for past lessons.
      expect(notifService.scheduled, isEmpty);

      // The session is saved but without the flag.
      final saved = (await sessionRepo.getAll()).data!;
      expect(saved.first.reminderScheduled, isFalse);
    });

    test('arms the reminder when the lesson is future for the injected clock (#365)',
        () async {
      // The lesson is past for the real wall clock but future for the
      // injected one: the clock decides, not DateTime.now().
      final fixed = DateTime(2026, 1, 1, 9, 0);
      final clocked = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        notificationService: notifService,
        clock: _FixedClock(fixed),
      );
      final lessonTime = fixed.add(const Duration(hours: 2));

      final result = await clocked.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: lessonTime,
        durationMinutes: 45,
      );

      expect(result.data, isTrue);
      expect(notifService.scheduled, hasLength(1));
      expect(notifService.scheduled.single.startTime, lessonTime);
    });

    test('cancelLesson cancels the armed OS reminder', () async {
      final futureTime = DateTime.now().add(const Duration(days: 1));
      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: futureTime,
      );

      final sessionId = (await sessionRepo.getAll()).data!.single.id;
      await svc.cancelLesson(sessionId);

      // The OS reminder was cancelled and the armed flag cleared so the
      // engagement timer does not keep treating it as handled (#476).
      expect(notifService.cancelled, hasLength(1));
      expect(notifService.cancelled.single, sessionId);
      final saved = (await sessionRepo.get(sessionId)).data!;
      expect(saved.status, SessionStatus.cancelled);
      expect(saved.reminderScheduled, isFalse);
    });

    test('reconciliation clears a reminderScheduled flag whose OS alarm is gone',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      await sessionRepo.save(
        'lesson-lost',
        Session(
          id: 'lesson-lost',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: futureTime,
          status: SessionStatus.planned,
          reminderScheduled: true,
        ),
      );

      final result = await svc.reconcileLessonReminders();

      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
      final saved = (await sessionRepo.get('lesson-lost')).data!;
      expect(saved.reminderScheduled, isFalse,
          reason: 'the foreground timer must take over after an OS alarm loss');
    });

    test('reconciliation keeps the flag when the OS still holds the alarm',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      await sessionRepo.save(
        'lesson-armed',
        Session(
          id: 'lesson-armed',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: futureTime,
          status: SessionStatus.planned,
          reminderScheduled: true,
        ),
      );
      notifService.pendingIds.add(
        NotificationService.lessonNotificationId('lesson-armed'),
      );

      final result = await svc.reconcileLessonReminders();

      expect(result.data, 0);
      final saved = (await sessionRepo.get('lesson-armed')).data!;
      expect(saved.reminderScheduled, isTrue);
    });

    test('reconciliation reports failure when the OS pending list cannot be read',
        () async {
      final failing = _FailingPendingNotificationService();
      final failingSvc = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        notificationService: failing,
      );

      final result = await failingSvc.reconcileLessonReminders();

      expect(result.isFailure, isTrue);
    });

    test('scheduleLesson arms no OS reminder while lesson notifications are off',
        () async {
      lessonRemindersEnabled = false;

      final result = await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
        durationMinutes: 45,
      );

      expect(result.data, isTrue);
      expect(notifService.scheduled, isEmpty,
          reason: 'a disabled lesson channel must never arm an OS alarm');
      final saved = (await sessionRepo.getAll()).data!.single;
      expect(saved.reminderScheduled, isFalse);
    });

    test('rescheduleLesson cancels the old alarm and arms no new one while off',
        () async {
      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final sessionId = (await sessionRepo.getAll()).data!.single.id;
      notifService.scheduled.clear();
      notifService.cancelled.clear();
      lessonRemindersEnabled = false;

      await svc.rescheduleLesson(
        sessionId: sessionId,
        newStartTime: DateTime.now().add(const Duration(days: 5)),
        durationMinutes: 45,
      );

      expect(notifService.cancelled, [sessionId]);
      expect(notifService.scheduled, isEmpty);
      final saved = (await sessionRepo.get(sessionId)).data!;
      expect(saved.reminderScheduled, isFalse);
    });

    test('reconciliation cancels armed alarms and clears flags when off',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      await sessionRepo.save(
        'lesson-armed',
        Session(
          id: 'lesson-armed',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: futureTime,
          status: SessionStatus.planned,
          reminderScheduled: true,
        ),
      );
      notifService.pendingIds
          .add(NotificationService.lessonNotificationId('lesson-armed'));
      lessonRemindersEnabled = false;

      final result = await svc.reconcileLessonReminders();

      expect(result.data, 1);
      expect(notifService.cancelled, ['lesson-armed']);
      final saved = (await sessionRepo.get('lesson-armed')).data!;
      expect(saved.reminderScheduled, isFalse,
          reason: 'a disabled channel must not leave an OS alarm armed');
    });

    test('reconciliation cancels an armed alarm whose flag is missing when off',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      await sessionRepo.save(
        'lesson-unflagged',
        Session(
          id: 'lesson-unflagged',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: futureTime,
          status: SessionStatus.planned,
        ),
      );
      notifService.pendingIds
          .add(NotificationService.lessonNotificationId('lesson-unflagged'));
      lessonRemindersEnabled = false;

      final result = await svc.reconcileLessonReminders();

      expect(result.data, 1);
      expect(notifService.cancelled, ['lesson-unflagged']);
    });

    test('reconciliation re-arms upcoming lessons when notifications come back',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      await sessionRepo.save(
        'lesson-off',
        Session(
          id: 'lesson-off',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: futureTime,
          status: SessionStatus.planned,
        ),
      );

      final result = await svc.reconcileLessonReminders();

      expect(result.data, 1);
      expect(notifService.scheduled, hasLength(1));
      expect(notifService.scheduled.single.sessionId, 'lesson-off');
      final saved = (await sessionRepo.get('lesson-off')).data!;
      expect(saved.reminderScheduled, isTrue);
    });

    test('reconciliation persists a missing flag for an armed OS alarm',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      await sessionRepo.save(
        'lesson-flag-lost',
        Session(
          id: 'lesson-flag-lost',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: futureTime,
          status: SessionStatus.planned,
        ),
      );
      notifService.pendingIds
          .add(NotificationService.lessonNotificationId('lesson-flag-lost'));

      final result = await svc.reconcileLessonReminders();

      expect(result.data, 1);
      expect(notifService.scheduled, isEmpty,
          reason: 'the OS already holds the alarm; do not schedule it twice');
      final saved = (await sessionRepo.get('lesson-flag-lost')).data!;
      expect(saved.reminderScheduled, isTrue);
    });

    test('rescheduleLesson cancels the old alarm and arms a new one', () async {
      final originalTime = DateTime.now().add(const Duration(days: 1));
      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: originalTime,
      );

      final sessionId = (await sessionRepo.getAll()).data!.single.id;
      notifService.scheduled.clear();
      notifService.cancelled.clear();

      final newTime = DateTime.now().add(const Duration(days: 5));
      await svc.rescheduleLesson(
        sessionId: sessionId,
        newStartTime: newTime,
        durationMinutes: 45,
      );

      // Old alarm cancelled, new one armed.
      expect(notifService.cancelled, hasLength(1));
      expect(notifService.cancelled.single, sessionId);
      expect(notifService.scheduled, hasLength(1));
      expect(notifService.scheduled.single.startTime, newTime);

      // The persisted session has the flag set again.
      final saved = (await sessionRepo.getAll()).data!.single;
      expect(saved.reminderScheduled, isTrue);
      expect(saved.startTime, newTime);
    });

    test('a failed re-read after arming does not persist reminderScheduled (#1578)', () async {
      final futureTime = DateTime.now().add(const Duration(days: 1));

      // The OS alarm arms, but the re-read of the freshly saved session
      // fails: the stale in-memory snapshot must not be written back.
      sessionRepo.returnFailureOnGet = true;
      final result = await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: futureTime,
        durationMinutes: 45,
      );

      expect(result.data, isTrue);
      expect(notifService.scheduled, hasLength(1));
      final saved = (await sessionRepo.getAll()).data!;
      expect(saved.single.reminderScheduled, isFalse);
    });

    test('rescheduleLesson reports a stale alarm when the old cancel fails '
        'and no new alarm is armed (#1578)', () async {
      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final sessionId = (await sessionRepo.getAll()).data!.single.id;
      notifService.failCancels = true;
      notifService.scheduled.clear();

      // A past start time means _armLessonReminder skips scheduling, so a
      // failed cancel leaves the old alarm armed: that must be reported.
      final result = await svc.rescheduleLesson(
        sessionId: sessionId,
        newStartTime: DateTime.now().subtract(const Duration(hours: 1)),
        durationMinutes: 45,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('stale alarm'));
      expect(notifService.scheduled, isEmpty);
    });

    test('rescheduleLesson re-arms over a failed cancel for a future lesson (#1578)',
        () async {
      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final sessionId = (await sessionRepo.getAll()).data!.single.id;
      notifService.failCancels = true;
      notifService.scheduled.clear();

      // The re-arm reuses the session-derived notification id, replacing
      // the old alarm, so the stale cancel does not leave a stale alarm.
      final newTime = DateTime.now().add(const Duration(days: 5));
      final result = await svc.rescheduleLesson(
        sessionId: sessionId,
        newStartTime: newTime,
        durationMinutes: 45,
      );

      expect(result.isSuccess, isTrue);
      expect(notifService.scheduled, hasLength(1));
      expect(notifService.scheduled.single.startTime, newTime);
    });

    test('acceptPendingAction parks a moved lesson as executed-unconfirmed '
        'when its reminder cannot be re-armed (#3783)', () async {
      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final sessionId = (await sessionRepo.getAll()).data!.single.id;
      final target = DateTime.now().add(const Duration(days: 5));
      pendingActionRepo.addAction(PendingActionModel(
        id: 'reschedule-reminder-fail',
        studentId: 'test-student',
        actionType: 'reschedule',
        topicTitle: 'Kinematics',
        sessionId: sessionId,
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'sub_physics',
          'scheduledTime': target.toIso8601String(),
          'durationMinutes': 45,
        },
      ));
      // Both the old alarm cancel and the new alarm arm fail: the lesson
      // move is still persisted before that reminder work runs.
      notifService.failCancels = true;
      notifService.failSchedules = true;

      final result = await svc.acceptPendingAction('reschedule-reminder-fail');

      expect(result.isSuccess, isTrue,
          reason: 'the lesson move succeeded; only its reminder is uncertain');
      final stored =
          (await pendingActionRepo.get('reschedule-reminder-fail')).data!;
      expect(stored.status, 'executed-unconfirmed',
          reason: 'a retry would move the lesson a second time');
      final moved = (await sessionRepo.get(sessionId)).data!;
      expect(moved.startTime, target);

      // A second accept must not re-execute the action.
      final retry = await svc.acceptPendingAction('reschedule-reminder-fail');
      expect(retry.data, isFalse);
      expect((await sessionRepo.get(sessionId)).data!.startTime, target);
    });

    test('cancelLessonReminderFor cancels the OS reminder without touching the session', () async {
      final futureTime = DateTime.now().add(const Duration(days: 1));
      await svc.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: futureTime,
      );

      final sessionId = (await sessionRepo.getAll()).data!.single.id;
      final before = (await sessionRepo.getAll()).data!.single;
      notifService.cancelled.clear();

      final result = await svc.cancelLessonReminderFor(sessionId);

      expect(result.data, isTrue);
      // The OS one-shot is cancelled...
      expect(notifService.cancelled, [sessionId]);
      // ...but the lesson itself is untouched: not cancelled, flag intact.
      final saved = (await sessionRepo.getAll()).data!.single;
      expect(saved.status, before.status);
      expect(saved.reminderScheduled, isTrue);
    });

    test('cancelLessonReminderFor reports false without a notificationService', () async {
      final svcNoNs = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );

      final result = await svcNoNs.cancelLessonReminderFor('some-session');

      expect(result.data, isFalse);
      expect(result.isSuccess, isTrue);
    });

    test('scheduleLesson without notificationService does not arm reminders', () async {
      // A service created without a NotificationService should still work
      // and simply skip OS reminder arming.
      final svcNoNs = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: FakeSessionRepository(),
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
      );

      final result = await svcNoNs.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );

      expect(result.data, isTrue);
      // No crash, no reminder scheduled.
      expect(notifService.scheduled, isEmpty);
    });
  });
  group('student-scoped session queries (#1732)', () {
    Session seeded(
      String id,
      String studentId,
      DateTime startTime, {
      int minutes = 60,
      bool completed = false,
    }) {
      return Session(
        id: id,
        studentId: studentId,
        subjectId: 'sub_physics',
        topicId: 'topic-$id',
        startTime: startTime,
        plannedDurationMinutes: minutes,
        completed: completed,
        type: SessionType.tutoring,
        status: completed ? SessionStatus.completed : SessionStatus.planned,
        tutorMetadata: TutorMetadata(topicTitle: id),
      );
    }

    test('scheduled lessons only include the current student', () async {
      final now = DateTime.now();
      await sessionRepo.save(
          'own-1', seeded('own-1', 'test-student', now.add(const Duration(hours: 1))));
      await sessionRepo.save(
          'other-1', seeded('other-1', 'other-student', now.add(const Duration(hours: 2))));

      final lessons = (await service.getScheduledLessons()).data!;
      expect(lessons.map((s) => s.id), ['own-1']);
    });

    test('missed lessons only include the current student', () async {
      final now = DateTime.now();
      await sessionRepo.save(
          'own-missed', seeded('own-missed', 'test-student', now.subtract(const Duration(hours: 3))));
      await sessionRepo.save(
          'other-missed', seeded('other-missed', 'other-student', now.subtract(const Duration(hours: 4))));

      final missed = (await service.getMissedLessons()).data!;
      expect(missed.map((s) => s.id), ['own-missed']);
    });

    test('dismissAllMissed never completes another student lesson', () async {
      final now = DateTime.now();
      await sessionRepo.save(
          'own-missed', seeded('own-missed', 'test-student', now.subtract(const Duration(hours: 3))));
      await sessionRepo.save(
          'other-missed', seeded('other-missed', 'other-student', now.subtract(const Duration(hours: 3))));

      final result = await service.dismissAllMissed();
      expect(result.isSuccess, isTrue);
      // Master semantics (#2288): a dismissed lesson is cancelled with
      // completed:false, never completed:true.
      final own = (await sessionRepo.get('own-missed')).data!;
      expect(own.status, SessionStatus.cancelled);
      expect(own.completed, isFalse);
      final other = (await sessionRepo.get('other-missed')).data!;
      expect(other.status, SessionStatus.planned);
      expect(other.completed, isFalse);
    });

    test('scheduling conflict ignores another student sessions', () async {
      final now = DateTime.now();
      final start = now.add(const Duration(hours: 1));
      await sessionRepo.save(
          'other-1', seeded('other-1', 'other-student', start));

      final conflict = await service.hasSchedulingConflict(
        startTime: start.add(const Duration(minutes: 30)),
        durationMinutes: 30,
      );
      expect(conflict.data, isFalse);

      await sessionRepo.save(
          'own-1', seeded('own-1', 'test-student', start));
      final ownConflict = await service.hasSchedulingConflict(
        startTime: start.add(const Duration(minutes: 30)),
        durationMinutes: 30,
      );
      expect(ownConflict.data, isTrue);
    });

    test('daily cap ignores another student planned minutes', () async {
      final day = DateTime.now().add(const Duration(days: 2));
      final dayStart = DateTime(day.year, day.month, day.day, 9);
      await sessionRepo.save(
        'other-booked',
        seeded('other-booked', 'other-student', dayStart, minutes: 40),
      );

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

      // 40min already booked for the OTHER student must not block a
      // 30min booking under this student's 60min cap.
      final result = await capped.scheduleLesson(
        topicId: 'topic-own',
        topicTitle: 'Own Topic',
        subjectId: 'sub_physics',
        scheduledTime: dayStart.add(const Duration(hours: 2)),
        durationMinutes: 30,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isTrue);
    });
  });


  group('schedule/reschedule conflict gate (#2287)', () {
    DateTime futureSlot(int hour) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day + 2, hour);
    }

    Future<Session> seedLesson(String id, DateTime start, int minutes) async {
      final session = Session(
        id: id,
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-$id',
        type: SessionType.tutoring,
        startTime: start,
        plannedDurationMinutes: minutes,
        completed: false,
        tutorMetadata: TutorMetadata(topicTitle: 'Seeded $id'),
      );
      await sessionRepo.save(session.id, session);
      return session;
    }

    test('scheduleLesson overlapping an existing lesson is refused and '
        'writes nothing', () async {
      final start = futureSlot(9);
      await seedLesson('existing-1', start, 60);

      final result = await service.scheduleLesson(
        topicId: 'topic-new',
        topicTitle: 'Overlapping',
        subjectId: 'sub_physics',
        scheduledTime: start.add(const Duration(minutes: 30)),
        durationMinutes: 30,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('conflict'));
      final all = (await sessionRepo.getAll()).data!;
      expect(all, hasLength(1));
      expect(all.single.id, 'existing-1');
    });

    test('scheduleLesson in a free (adjacent) slot succeeds', () async {
      final start = futureSlot(9);
      await seedLesson('existing-1', start, 60);

      final result = await service.scheduleLesson(
        topicId: 'topic-new',
        topicTitle: 'Adjacent',
        subjectId: 'sub_physics',
        // Starts exactly when the existing lesson ends: no overlap.
        scheduledTime: start.add(const Duration(minutes: 60)),
        durationMinutes: 30,
      );

      expect(result.data, isTrue);
      expect((await sessionRepo.getAll()).data, hasLength(2));
    });

    test('rescheduleLesson onto another lesson is refused and keeps the '
        'original slot', () async {
      final start = futureSlot(9);
      await seedLesson('existing-1', start, 60);
      final original = futureSlot(14);
      await seedLesson('movable-1', original, 30);

      final result = await service.rescheduleLesson(
        sessionId: 'movable-1',
        newStartTime: start.add(const Duration(minutes: 15)),
        durationMinutes: 30,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('conflict'));
      final stored = (await sessionRepo.get('movable-1')).data!;
      expect(stored.startTime, original);
    });

    test('rescheduleLesson to its own slot succeeds (self excluded)',
        () async {
      final start = futureSlot(9);
      await seedLesson('movable-1', start, 45);

      final result = await service.rescheduleLesson(
        sessionId: 'movable-1',
        newStartTime: start,
        durationMinutes: 45,
      );

      expect(result.data, isTrue);
      expect((await sessionRepo.get('movable-1')).data!.startTime, start);
    });

    test('rescheduleLesson to a free slot succeeds', () async {
      await seedLesson('existing-1', futureSlot(9), 60);
      await seedLesson('movable-1', futureSlot(14), 30);
      final target = futureSlot(11);

      final result = await service.rescheduleLesson(
        sessionId: 'movable-1',
        newStartTime: target,
        durationMinutes: 30,
      );

      expect(result.data, isTrue);
      expect((await sessionRepo.get('movable-1')).data!.startTime, target);
    });
  });

  group('cancelled lessons are not completions (#2288)', () {
    test('cancelLesson persists cancelled/completed:false, frees the slot, '
        'and does not count as completed', () async {
      final start = DateTime.now().add(const Duration(days: 1));
      await service.scheduleLesson(
        topicId: 'topic-1',
        topicTitle: 'Kinematics',
        subjectId: 'sub_physics',
        scheduledTime: start,
        durationMinutes: 30,
      );
      final booked = (await sessionRepo.getAll()).data!.single;

      final result = await service.cancelLesson(booked.id);
      expect(result.data, isTrue);

      final stored = (await sessionRepo.get(booked.id)).data!;
      expect(stored.status, SessionStatus.cancelled);
      expect(stored.completed, isFalse);
      // Mirrors SessionRepository.getTodayCompletedSessionCount.
      final completedCount = (await sessionRepo.getAll())
          .data!
          .where((s) => s.completed)
          .length;
      expect(completedCount, 0);
      // A cancelled lesson no longer blocks its slot.
      final rebooked = await service.scheduleLesson(
        topicId: 'topic-2',
        topicTitle: 'Rebooked',
        subjectId: 'sub_physics',
        scheduledTime: start,
        durationMinutes: 30,
      );
      expect(rebooked.data, isTrue);
    });
  });

  group('running lessons are not missed (#2627)', () {
    Future<Session> seedDirect({
      required String id,
      required DateTime start,
      required int minutes,
      SessionStatus status = SessionStatus.planned,
    }) async {
      final session = Session(
        id: id,
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-$id',
        type: SessionType.tutoring,
        startTime: start,
        plannedDurationMinutes: minutes,
        completed: false,
        status: status,
        tutorMetadata: TutorMetadata(topicTitle: 'Seeded $id'),
      );
      await sessionRepo.save(session.id, session);
      return session;
    }

    test('a 120-minute lesson started 70 minutes ago is scheduled, '
        'never missed', () async {
      final now = DateTime.now();
      await seedDirect(
        id: 'long-running',
        start: now.subtract(const Duration(minutes: 70)),
        minutes: 120,
      );

      final scheduled = (await service.getScheduledLessons()).data!;
      expect(scheduled.map((s) => s.id), contains('long-running'));
      final missed = (await service.getMissedLessons()).data!;
      expect(missed.map((s) => s.id), isNot(contains('long-running')));
    });

    test('an in-progress lesson past its planned end is never missed',
        () async {
      final now = DateTime.now();
      await seedDirect(
        id: 'overtime-running',
        start: now.subtract(const Duration(hours: 3)),
        minutes: 30,
        status: SessionStatus.inProgress,
      );

      final missed = (await service.getMissedLessons()).data!;
      expect(missed.map((s) => s.id), isNot(contains('overtime-running')));
      final scheduled = (await service.getScheduledLessons()).data!;
      expect(scheduled.map((s) => s.id), contains('overtime-running'));
    });

    test('dismissAllMissed cannot complete or cancel a still-running '
        'lesson', () async {
      final now = DateTime.now();
      await seedDirect(
        id: 'long-running',
        start: now.subtract(const Duration(minutes: 70)),
        minutes: 120,
      );
      await seedDirect(
        id: 'overtime-running',
        start: now.subtract(const Duration(hours: 3)),
        minutes: 30,
        status: SessionStatus.inProgress,
      );

      await service.dismissAllMissed();

      final longStored = (await sessionRepo.get('long-running')).data!;
      expect(longStored.status, SessionStatus.planned);
      expect(longStored.completed, isFalse);
      final overtime = (await sessionRepo.get('overtime-running')).data!;
      expect(overtime.status, SessionStatus.inProgress);
      expect(overtime.completed, isFalse);
    });

    test('a lesson whose planned end has passed is missed and dismissible',
        () async {
      final now = DateTime.now();
      await seedDirect(
        id: 'truly-missed',
        start: now.subtract(const Duration(hours: 3)),
        minutes: 30,
      );

      final missed = (await service.getMissedLessons()).data!;
      expect(missed.map((s) => s.id), contains('truly-missed'));

      await service.dismissAllMissed();
      final stored = (await sessionRepo.get('truly-missed')).data!;
      expect(stored.status, SessionStatus.cancelled);
      expect(stored.completed, isFalse);
    });
  });

  group('lesson classification uses duration and the injected clock (#358)',
      () {
    final fixedNow = DateTime(2026, 5, 10, 12, 0);

    Future<void> seed({
      required String id,
      required DateTime start,
      required int minutes,
    }) async {
      final session = Session(
        id: id,
        studentId: 'test-student',
        subjectId: 'sub_physics',
        topicId: 'topic-$id',
        type: SessionType.tutoring,
        startTime: start,
        plannedDurationMinutes: minutes,
        completed: false,
        status: SessionStatus.planned,
        tutorMetadata: TutorMetadata(topicTitle: 'Seeded $id'),
      );
      await sessionRepo.save(session.id, session);
    }

    PlannerService fixedClockService() => createPlannerService(
          repository: masteryRepo,
          topicRepository: topicRepo,
          planRepo: planRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          clock: _FixedClock(fixedNow),
        );

    test('a 90-minute lesson is not missed 61 minutes after start',
        () async {
      await seed(
        id: 'long-lesson',
        start: fixedNow.subtract(const Duration(minutes: 61)),
        minutes: 90,
      );

      final svc = fixedClockService();
      final missed = (await svc.getMissedLessons()).data!;
      expect(missed.map((s) => s.id), isNot(contains('long-lesson')));
      final scheduled = (await svc.getScheduledLessons()).data!;
      expect(scheduled.map((s) => s.id), contains('long-lesson'));
    });

    test('a 30-minute lesson is missed after it ends', () async {
      await seed(
        id: 'short-lesson',
        start: fixedNow.subtract(const Duration(minutes: 40)),
        minutes: 30,
      );

      final svc = fixedClockService();
      final missed = (await svc.getMissedLessons()).data!;
      expect(missed.map((s) => s.id), contains('short-lesson'));
      final scheduled = (await svc.getScheduledLessons()).data!;
      expect(scheduled.map((s) => s.id), isNot(contains('short-lesson')));
    });

    test('dismissAllMissed acts only on lessons the fixed clock calls missed',
        () async {
      await seed(
        id: 'still-running',
        start: fixedNow.subtract(const Duration(minutes: 61)),
        minutes: 90,
      );
      await seed(
        id: 'ended',
        start: fixedNow.subtract(const Duration(minutes: 40)),
        minutes: 30,
      );

      await fixedClockService().dismissAllMissed();

      final running = (await sessionRepo.get('still-running')).data!;
      expect(running.status, SessionStatus.planned);
      final ended = (await sessionRepo.get('ended')).data!;
      expect(ended.status, SessionStatus.cancelled);
      expect(ended.completed, isFalse);
    });
  });

  group('getScheduledLessons', () {
    List<String>? capturedLogs;

    void installLogCapture() {
      capturedLogs = [];
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) capturedLogs!.add(message);
      };
    }

    tearDown(() {
      if (capturedLogs != null) debugPrint = debugPrintThrottled;
    });

    test('returns the lessons that are still running', () async {
      final now = DateTime.now();
      await sessionRepo.save(
        'upcoming',
        Session(
          id: 'upcoming',
          studentId: 'test-student',
          topicId: 'topic',
          startTime: now.add(const Duration(minutes: 20)),
          plannedDurationMinutes: 60,
        ),
      );
      await sessionRepo.save(
        'finished',
        Session(
          id: 'finished',
          studentId: 'test-student',
          topicId: 'topic',
          startTime: now.subtract(const Duration(days: 2)),
          plannedDurationMinutes: 60,
        ),
      );

      final result = await service.getScheduledLessons();

      expect(result.isSuccess, isTrue);
      expect(result.data!.map((s) => s.id), ['upcoming']);
    });

    test('a failed repository read is logged and returned as a failure',
        () async {
      installLogCapture();
      sessionRepo.returnFailureOnGetAll = true;

      final result = await service.getScheduledLessons();

      expect(
        result.isFailure,
        isTrue,
        reason: 'a failed read must never masquerade as "no lessons"',
      );
      expect(result.error, contains('get all failure'));
      expect(
        capturedLogs!.any(
          (l) => l.contains('Failed to read sessions for scheduled lessons'),
        ),
        isTrue,
        reason: 'the repository error must be logged, not swallowed',
      );
      expect(
        capturedLogs!.any((l) => l.contains('get all failure')),
        isTrue,
        reason: 'the log must carry the underlying repository error',
      );
    });

    test('a throwing repository read is returned as a failure', () async {
      sessionRepo.throwOnGetAll = true;

      final result = await service.getScheduledLessons();

      expect(result.isFailure, isTrue);
      expect(result.error, contains('get all sessions error'));
    });
  });
}
