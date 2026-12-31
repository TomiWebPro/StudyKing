import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'planner_service_test_helpers.dart';

class _UnreadableRoadmaps extends FakeRoadmapRepository {
  @override
  Future<Result<List<RoadmapModel>>> getRoadmapsByStudent(String id) async =>
      Result.failure('unreadable');
}

class _UnreadablePending extends FakePendingActionRepository {
  @override
  Future<Result<List<PendingActionModel>>> getPending(String id) async =>
      Result.failure('unreadable');
}

void main() {
  late FakeSessionRepository sessions;
  late FakeRoadmapRepository roadmaps;
  late RecordingNotificationService notifications;

  setUp(() {
    sessions = FakeSessionRepository();
    roadmaps = FakeRoadmapRepository();
    notifications = RecordingNotificationService();
  });

  PlannerService service() => createPlannerService(
        sessionRepo: sessions,
        roadmapRepo: roadmaps,
        planRepo: FakePlanRepository(),
        planContextRepo: FakePlanContextRepository(),
        pendingActionRepo: FakePendingActionRepository(),
        adherenceRepo: FakeAdherenceRepo(),
        planOrchestrator: FakePlanAdherenceOrchestrator(),
        notificationService: notifications,
        lessonRemindersEnabledProvider: () => true,
      );

  final tomorrow = DateTime.now().add(const Duration(days: 1));
  Future<List<Session>> stored() async => (await sessions.getAll()).data!;

  test('lesson durations outside 1..1440 write nothing (#2047)', () async {
    for (final minutes in [0, -30, 1441]) {
      final booked = await service().scheduleLesson(
        topicId: 't',
        topicTitle: 'Algebra',
        subjectId: 's',
        scheduledTime: tomorrow,
        durationMinutes: minutes,
      );
      final moved = await service().rescheduleLesson(
        sessionId: 'x',
        newStartTime: tomorrow,
        durationMinutes: minutes,
      );
      final conflict = await service().hasSchedulingConflict(
        startTime: tomorrow,
        durationMinutes: minutes,
      );
      expect(booked.isFailure, isTrue, reason: '$minutes');
      expect(moved.isFailure, isTrue, reason: '$minutes');
      expect(conflict.isFailure, isTrue, reason: '$minutes');
    }
    expect(await stored(), isEmpty);
  });

  test('roadmaps of zero or negative days are refused (#1745)', () async {
    for (final days in [0, -5, 366]) {
      final created = await service().createRoadmap(
          goal: 'g', days: days, l10n: AppLocalizationsEn());
      expect(created.isFailure, isTrue, reason: '$days');
    }
    expect((await roadmaps.getAllRoadmaps()).data, isEmpty);
  });

  test('a failed cancellation save leaves the alarm armed (#1256)', () async {
    final planner = service();
    await planner.scheduleLesson(
      topicId: 't',
      topicTitle: 'Algebra',
      subjectId: 's',
      scheduledTime: tomorrow,
    );
    final id = (await stored()).single.id;
    notifications.cancelled.clear();
    sessions.returnFailureOnSave = true;

    final result = await planner.cancelLesson(id);

    expect(result.isFailure, isTrue);
    expect(notifications.cancelled, isEmpty);
  });

  test('an alarm whose flag cannot be saved is taken back (#883)', () async {
    // The booking itself saves; the reminder flag write after it fails.
    sessions.failSaveFromCall = 2;

    await service().scheduleLesson(
      topicId: 't',
      topicTitle: 'Algebra',
      subjectId: 's',
      scheduledTime: tomorrow,
    );

    final session = (await stored()).single;
    expect(session.reminderScheduled, isFalse);
    expect(notifications.scheduled, hasLength(1));
    expect(notifications.cancelled, [session.id]);
  });

  test('a failed roadmap or pending read is a failure (#2843)', () async {
    final planner = createPlannerService(
      roadmapRepo: _UnreadableRoadmaps(),
      pendingActionRepo: _UnreadablePending(),
    );
    expect((await planner.loadRoadmaps()).isFailure, isTrue);
    expect((await planner.loadPendingActions()).isFailure, isTrue);
  });

  test('un-checking a milestone demotes a completed roadmap (#1241)', () async {
    final planner = service();
    final roadmap = (await planner.createRoadmap(
            goal: 'g', days: 7, l10n: AppLocalizationsEn()))
        .data!;
    final milestone = roadmap.milestones.single.id;
    final done = await planner.toggleMilestoneCompletion(
        roadmapId: roadmap.id, milestoneId: milestone, isCompleted: true);
    expect(done.data!.status, 'completed');

    final undone = await planner.toggleMilestoneCompletion(
        roadmapId: roadmap.id, milestoneId: milestone, isCompleted: false);
    expect(undone.data!.status, 'active');
  });
}
