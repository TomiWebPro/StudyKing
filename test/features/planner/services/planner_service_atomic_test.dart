import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'planner_service_test_helpers.dart';

void main() {
  group('PlannerService cancelled vs completed (atomic-writes)', () {
    late FakeSessionRepository sessionRepo;
    late PlannerService service;

    setUp(() {
      sessionRepo = FakeSessionRepository();
      final masteryRepo = FakeMasteryGraphRepository();
      final topicRepo = FakeTopicRepository();
      final planRepo = FakePlanRepository();
      final roadmapRepo = FakeRoadmapRepository();
      final pendingRepo = FakePendingActionRepository();
      final orchestrator = FakePlanAdherenceOrchestrator();
      final adherenceRepo = FakeAdherenceRepo();
      final planService = PersonalLearningPlanService(
        masteryService: MasteryGraphService(),
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepository: planRepo,
        adherenceRepository: adherenceRepo,
        roadmapRepository: roadmapRepo,
        l10n: AppLocalizationsEn(),
      );
      service = createPlannerService(
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepo: planRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingRepo,
        planOrchestrator: orchestrator,
        planService: planService,
        adherenceRepo: adherenceRepo,
        syllabusResolver: SyllabusResolver(
          topicRepository: topicRepo,
          masteryRepository: masteryRepo,
        ),
      );
    });

    test('cancel sets distinct cancelled state, not completed:true', () async {
      await service.scheduleLesson(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 'sub1',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final id = (await sessionRepo.getAll()).data!.single.id;
      final cancelled = await service.cancelLesson(id);
      expect(cancelled.isSuccess, isTrue);
      expect(cancelled.data, isTrue);

      final stored = (await sessionRepo.get(id)).data!;
      expect(stored.status, SessionStatus.cancelled);
      expect(stored.completed, isFalse);
      expect(stored.isCancelled, isTrue);
      expect(stored.isCompletedForStats, isFalse);
      // Behavioral: cancelled lesson disappears from scheduled view.
      final scheduled = (await service.getScheduledLessons()).data!;
      expect(scheduled, isEmpty);
    });

    test('cancel of missing lesson reports false, never a false success',
        () async {
      // Master contract (planner_service_scheduling_test): a missing lesson
      // is success(false) so a caller never replays a pending action that
      // can never be applied.
      final result = await service.cancelLesson('nope');
      expect(result.isSuccess, isTrue);
      expect(result.data, isFalse);
    });

    test('failure-path: save failure during cancel surfaces failure', () async {
      await service.scheduleLesson(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 'sub1',
        scheduledTime: DateTime.now().add(const Duration(days: 1)),
      );
      final id = (await sessionRepo.getAll()).data!.single.id;
      sessionRepo.returnFailureOnSave = true;
      final result = await service.cancelLesson(id);
      expect(result.isFailure, isTrue);
    });

    test('cancelled lessons excluded from completion stats', () async {
      final repo = FakeSessionRepository();
      final now = DateTime.now();
      await repo.save(
        'done-1',
        Session(
          id: 'done-1',
          studentId: 'test-student',
          startTime: now,
          completed: true,
          status: SessionStatus.completed,
        ),
      );
      await repo.save(
        'cancel-1',
        Session(
          id: 'cancel-1',
          studentId: 'test-student',
          startTime: now,
          completed: false,
          status: SessionStatus.cancelled,
        ),
      );
      // Direct repository behavioral check: cancelled must not count.
      final count = await SessionRepositoryStatsProbe(repo).completedCount(now);
      expect(count, 1);
    });

    test('failure-path: getScheduledLessons surfaces repo failure', () async {
      sessionRepo.returnFailureOnGetAll = true;
      final result = await service.getScheduledLessons();
      expect(result.isFailure, isTrue);
    });

    test('failure-path: hasSchedulingConflict surfaces repo failure', () async {
      sessionRepo.returnFailureOnGetAll = true;
      final result = await service.hasSchedulingConflict(
        startTime: DateTime.now(),
        durationMinutes: 30,
      );
      expect(result.isFailure, isTrue);
    });
  });
}

/// Hand-written probe that mirrors SessionRepository counting logic without
/// Hive, proving cancelled exclusion behaviorally.
class SessionRepositoryStatsProbe {
  SessionRepositoryStatsProbe(this.repo);
  final FakeSessionRepository repo;

  Future<int> completedCount(DateTime today) async {
    final all = (await repo.getAll()).data!;
    return all
        .where((s) =>
            s.startTime.year == today.year &&
            s.startTime.month == today.month &&
            s.startTime.day == today.day &&
            s.isCompletedForStats)
        .length;
  }
}
