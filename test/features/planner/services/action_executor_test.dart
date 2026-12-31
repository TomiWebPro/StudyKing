import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/action_executor.dart';
import 'package:studyking/features/planner/services/planner_service.dart';

import '../../../helpers/fakes.dart';

class _FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  bool suggestFailure = false;
  bool suggestReturnsNull = false;
  bool regenerateCalled = false;
  double? lastAdjustmentFactor;
  String? lastStudentId;
  PersonalLearningPlan? regeneratedPlan = PersonalLearningPlan(
    studentId: 'student-1',
    generatedAt: DateTime(2025, 1, 1),
    dailyPlans: const [],
    summary: PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0.0,
      focusAreas: const [],
    ),
    recommendations: const [],
  );

  _FakePlanAdherenceOrchestrator() : super();

  @override
  Future<Result<PersonalLearningPlan?>> suggestRegeneration({required String studentId, double? adjustmentFactor}) async {
    regenerateCalled = true;
    lastAdjustmentFactor = adjustmentFactor;
    lastStudentId = studentId;
    if (suggestFailure) return Result.failure('suggest failed');
    if (suggestReturnsNull) return Result.success(null);
    return Result.success(regeneratedPlan);
  }

  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    return Result.success(const AdherenceDeviation());
  }
}

class FakePlannerService extends PlannerService {
  bool scheduleCalled = false;
  bool cancelCalled = false;
  bool regenerateCalled = false;
  String? lastTopicId;
  String? lastTopicTitle;
  String? lastSubjectId;
  DateTime? lastScheduledTime;
  int lastDurationMinutes = 30;
  String? lastSessionId;
  double? lastAdjustmentFactor;
  bool scheduleResult = true;
  bool scheduleShouldFail = false;
  String scheduleFailureMessage = 'schedule failed result';
  bool cancelResult = true;
  bool cancelShouldFail = false;
  bool regenerateResult = true;
  bool throwOnSchedule = false;
  bool throwOnCancel = false;
  bool throwOnRegenerate = false;
  String? lastActivePlanId;
  bool activateShouldFail = false;

  // Atomic in-place reschedule (1860): mirrors PlannerService.rescheduleLesson
  // semantics — one stored session per id, moved only on success.
  bool rescheduleCalled = false;
  int rescheduleCallCount = 0;
  String? lastRescheduleSessionId;
  DateTime? lastRescheduleTime;
  int lastRescheduleDurationMinutes = 30;
  DateTime? lastExpectedStartTime;
  bool rescheduleResult = true;
  bool rescheduleShouldFail = false;
  bool throwOnReschedule = false;
  final Map<String, DateTime> sessionTimes = {};
  bool hasConflict = false;
  bool conflictShouldFail = false;
  bool throwOnConflict = false;
  String? lastConflictExcludeSessionId;

  FakePlannerService({FakeTopicRepository? topicRepository})
      : super(
          planOrchestrator: _FakePlanAdherenceOrchestrator(),
          fixedStudentId: 'student-1',
          topicRepository: topicRepository,
        );

  final List<String> deletedPlanIds = [];

  @override
  Future<Result<void>> deletePlan(String planId) async {
    deletedPlanIds.add(planId);
    return Result.success(null);
  }

  @override
  Future<Result<bool>> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    int durationMinutes = 30,
  }) async {
    if (throwOnSchedule) throw Exception('Schedule failed');
    if (scheduleShouldFail) return Result.failure(scheduleFailureMessage);
    scheduleCalled = true;
    lastTopicId = topicId;
    lastTopicTitle = topicTitle;
    lastSubjectId = subjectId;
    lastScheduledTime = scheduledTime;
    lastDurationMinutes = durationMinutes;
    return Result.success(scheduleResult);
  }

  @override
  Future<Result<bool>> cancelLesson(String sessionId) async {
    if (throwOnCancel) throw Exception('Cancel failed');
    if (cancelShouldFail) return Result.failure('cancel failed');
    cancelCalled = true;
    lastSessionId = sessionId;
    return Result.success(cancelResult);
  }

  @override
  Future<Result<bool>> hasSchedulingConflict({
    required DateTime startTime,
    required int durationMinutes,
    String? excludeSessionId,
  }) async {
    if (throwOnConflict) throw Exception('Conflict check failed');
    if (conflictShouldFail) return Result.failure('conflict check failed');
    lastConflictExcludeSessionId = excludeSessionId;
    return Result.success(hasConflict);
  }

  @override
  Future<Result<Session?>> getSession(String sessionId) async {
    final startTime = sessionTimes[sessionId];
    if (startTime == null) return Result.success(null);
    return Result.success(Session(
      id: sessionId,
      studentId: 'student-1',
      startTime: startTime,
    ));
  }

  @override
  Future<Result<bool>> rescheduleLesson({
    required String sessionId,
    required DateTime newStartTime,
    int durationMinutes = 30,
    DateTime? expectedStartTime,
  }) async {
    if (throwOnReschedule) throw Exception('Reschedule failed');
    if (rescheduleShouldFail) return Result.failure('reschedule failed result');
    lastExpectedStartTime = expectedStartTime;
    final currentStart = sessionTimes[sessionId];
    if (expectedStartTime != null &&
        currentStart != null &&
        !currentStart.isAtSameMomentAs(expectedStartTime)) {
      // Mirrors the stale-original guard (#363): nothing is moved.
      return Result.failure(
        'Session $sessionId changed since this reschedule was proposed; '
        'nothing was moved',
      );
    }
    rescheduleCalled = true;
    rescheduleCallCount++;
    lastRescheduleSessionId = sessionId;
    lastRescheduleTime = newStartTime;
    lastRescheduleDurationMinutes = durationMinutes;
    if (rescheduleResult) {
      // In-place move: same session id, new start time — never a duplicate.
      sessionTimes[sessionId] = newStartTime;
    }
    return Result.success(rescheduleResult);
  }

  Future<bool> suggestPlanRegeneration({
    required String studentId,
    required double adjustmentFactor,
  }) async {
    if (throwOnRegenerate) throw Exception('Regenerate failed');
    regenerateCalled = true;
    lastAdjustmentFactor = adjustmentFactor;
    return regenerateResult;
  }

  @override
  Future<Result<void>> setActivePlanId(String planId) async {
    if (activateShouldFail) return Result.failure('activate failed');
    lastActivePlanId = planId;
    return Result.success(null);
  }

  // createPlan execution (#2781): the UI-confirmed pending action reaches
  // generatePlan exactly once.
  int generatePlanCallCount = 0;
  bool generatePlanShouldFail = false;
  bool throwOnGeneratePlan = false;
  bool generatePlanReturnsNull = false;
  String? lastGenerateCourse;
  int? lastGenerateDaysValue;
  int? lastGenerateHoursValue;

  @override
  Future<Result<PersonalLearningPlan?>> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    String? name,
    String? subjectId,
  }) async {
    generatePlanCallCount++;
    lastGenerateCourse = course;
    lastGenerateDaysValue = daysValue;
    lastGenerateHoursValue = hoursValue;
    if (throwOnGeneratePlan) throw Exception('generate plan failed');
    if (generatePlanShouldFail) return Result.failure('generate plan failure');
    if (generatePlanReturnsNull) return Result.success(null);
    return Result.success(PersonalLearningPlan(
      studentId: 'student-1',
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

/// A replacement time safely in the future relative to test execution
/// (the executor re-checks future-time validity for reschedules).
String _futureIso() =>
    DateTime.now().add(const Duration(days: 7)).toIso8601String();

PendingActionModel createAction({
  String id = 'action-1',
  String studentId = 'student-1',
  String actionType = 'schedule',
  String topicTitle = 'Algebra',
  String? sessionId,
  Map<String, dynamic> payload = const {},
  String status = 'pending',
}) {
  return PendingActionModel(
    id: id,
    studentId: studentId,
    actionType: actionType,
    topicTitle: topicTitle,
    sessionId: sessionId,
    payload: payload,
    status: status,
  );
}

void main() {
  group('ActionExecutor', () {
    late FakePlannerService plannerService;
    late FakeTopicRepository topicRepository;
    late ActionExecutor executor;

    setUp(() {
      // Accepting a pending action re-validates the topic before booking, so
      // the fake planner needs a topic store: topic-1 belongs to subject-1.
      topicRepository = FakeTopicRepository()
        ..addTopic(Topic(
          id: 'topic-1',
          subjectId: 'subject-1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ));
      plannerService = FakePlannerService(topicRepository: topicRepository);
      executor = ActionExecutor(plannerService: plannerService);
    });

    group('execute', () {
      test('hands a tool change to the tools and passes on their outcome '
          '(#166)', () async {
        final handed = <PendingActionModel>[];
        final withTools = PlannerService(
          localeName: 'en',
          applyToolChange: (action) async {
            handed.add(action);
            return Result.success(ActionExecutionOutcome.executedUnconfirmed);
          },
        );
        final action = createAction(actionType: 'toolChange');

        final result =
            await ActionExecutor(plannerService: withTools).execute(action);

        expect(result.data, ActionExecutionOutcome.executedUnconfirmed);
        expect(handed, [action]);
      });

      test('a tool change without tools is a failure, not a success',
          () async {
        final result =
            await executor.execute(createAction(actionType: 'toolChange'));

        expect(result.isFailure, isTrue);
      });

      test('returns failure for unknown action type', () async {
        final action = createAction(actionType: 'unknown');
        final result = await executor.execute(action);
        expect(result.isFailure, isTrue);
        expect(result.error, contains('Unknown action type'));
      });

      group('schedule', () {
        test('executes schedule action with valid payload', () async {
          final action = createAction(
            actionType: 'schedule',
            topicTitle: 'Algebra',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.scheduleCalled, isTrue);
          expect(plannerService.lastTopicId, 'topic-1');
          expect(plannerService.lastTopicTitle, 'Algebra');
          expect(plannerService.lastSubjectId, 'subject-1');
          expect(plannerService.lastDurationMinutes, 45);
        });

        test('uses default duration when not specified', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.lastDurationMinutes, 30);
        });

        test('returns failure when topicId is missing', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('returns failure when subjectId is missing', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('returns failure when scheduledTime is missing', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('returns failure when scheduledTime is invalid', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': 'invalid-date',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('returns failure and books nothing for a past scheduledTime',
            () async {
          // The proposal is accepted hours after it was recorded: the
          // executor must refuse to book a lesson in the past instead of
          // arming an already-overdue session (#2029).
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': DateTime.now()
                  .subtract(const Duration(hours: 1))
                  .toIso8601String(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('must be in the future'));
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('returns failure and books nothing when the topic was deleted',
            () async {
          // A topic deleted between proposal and acceptance must never book
          // a lesson for a ghost topic.
          topicRepository.removeTopic('topic-1');
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('Unknown topicId'));
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('returns failure when the topic no longer belongs to the '
            'payload subject', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-2',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('does not match topic'));
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('returns success with false when plannerService returns false', () async {
          plannerService.scheduleResult = false;
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.notExecuted);
        });

        test('propagates failure when plannerService returns Result.failure', () async {
          plannerService.scheduleShouldFail = true;
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('schedule failed result'));
        });

        test('returns failure when plannerService throws', () async {
          plannerService.throwOnSchedule = true;
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });
      });

      group('reschedule without sessionId', () {
        test('schedules new lesson when no sessionId in payload', () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isTrue);
          expect(plannerService.lastDurationMinutes, 45);
        });
      });

      group('reschedule', () {
        test('mentor-created reschedule (sessionId on model) moves original in place', () async {
          // Built exactly as MentorScheduleHandler._suggestRescheduleInner
          // builds it: sessionId on the model field, payload without it.
          final action = createAction(
            actionType: 'reschedule',
            topicTitle: 'Algebra',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
              'originalSessionStart': '2026-06-01T10:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.rescheduleCalled, isTrue);
          expect(plannerService.lastRescheduleSessionId, 'session-1');
          expect(plannerService.lastRescheduleDurationMinutes, 45);
          expect(plannerService.lastConflictExcludeSessionId, 'session-1');
          expect(plannerService.cancelCalled, isFalse,
              reason: 'the original must be moved, never cancelled first');
          expect(plannerService.scheduleCalled, isFalse,
              reason: 'an in-place move books no replacement lesson');
          expect(plannerService.sessionTimes['session-1'],
              equals(plannerService.lastRescheduleTime));
        });

        test('model sessionId wins over legacy payload sessionId', () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-model',
            payload: {
              'sessionId': 'session-payload',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(plannerService.rescheduleCalled, isTrue);
          expect(plannerService.lastRescheduleSessionId, 'session-model');
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
          expect(plannerService.lastExpectedStartTime, isNull,
              reason: 'legacy payloads have no original start to match');
        });

        test('passes the proposal start to rescheduleLesson', () async {
          final originalStart = DateTime(2026, 6, 1, 10);
          plannerService.sessionTimes['session-1'] = originalStart;
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
              'originalSessionStart': originalStart.toIso8601String(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(plannerService.lastExpectedStartTime, equals(originalStart));
        });

        test('stale originalSessionStart fails without moving the original',
            () async {
          final movedTime = DateTime.now().add(const Duration(days: 2));
          plannerService.sessionTimes['session-1'] = movedTime;
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
              'originalSessionStart':
                  DateTime(2026, 6, 1, 10).toIso8601String(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('changed'));
          expect(plannerService.sessionTimes['session-1'], equals(movedTime),
              reason: 'the session was moved after the proposal; leave it');
          expect(plannerService.rescheduleCalled, isFalse);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('invalid originalSessionStart fails before touching the original',
            () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
              'originalSessionStart': 'not-a-date',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.rescheduleCalled, isFalse);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('invalid replacement data never cancels original (missing topicId)', () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
              'originalSessionStart': '2026-06-01T10:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.rescheduleCalled, isFalse);
          expect(plannerService.lastSessionId, isNull);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('invalid replacement data never cancels original (invalid scheduledTime)', () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': 'bad-date',
              'durationMinutes': 45,
              'originalSessionStart': '2026-06-01T10:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.rescheduleCalled, isFalse);
          expect(plannerService.lastSessionId, isNull);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('invalid replacement data never cancels original (missing subjectId, legacy payload sessionId)', () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('executes reschedule with sessionId as an in-place move', () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 60,
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.rescheduleCalled, isTrue);
          expect(plannerService.lastRescheduleSessionId, 'session-1');
          expect(plannerService.lastRescheduleDurationMinutes, 60);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('retrying an accepted reschedule never creates a duplicate lesson', () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
            },
          );
          final first = await executor.execute(action);
          final second = await executor.execute(action);

          expect(first.isSuccess, isTrue);
          expect(second.isSuccess, isTrue);
          expect(plannerService.sessionTimes, hasLength(1),
              reason: 'each retry moves the same session in place');
          expect(plannerService.sessionTimes.keys, contains('session-1'));
        });

        test('returns failure and leaves original untouched on scheduling conflict', () async {
          plannerService.hasConflict = true;
          plannerService.sessionTimes['session-1'] =
              DateTime.now().add(const Duration(days: 1));
          final originalTime = plannerService.sessionTimes['session-1'];
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 45,
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('conflicts'));
          expect(plannerService.rescheduleCalled, isFalse);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
          expect(plannerService.sessionTimes['session-1'], equals(originalTime));
        });

        test('returns failure and touches nothing for a past scheduledTime', () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime':
                  DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
              'durationMinutes': 45,
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('future'));
          expect(plannerService.rescheduleCalled, isFalse);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('resolves session id from the action when payload lacks it',
            () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
              'durationMinutes': 60,
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.rescheduleCalled, isTrue);
          expect(plannerService.lastRescheduleSessionId, 'session-1');
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('returns failure without cancelling when original is missing',
            () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'gone-session',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('failed move reports failure without booking a replacement',
            () async {
          plannerService.rescheduleShouldFail = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('validates payload before cancelling the original', () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('failed in-place move leaves the original untouched', () async {
          plannerService.rescheduleShouldFail = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse,
              reason: 'the original is moved atomically, never cancelled first');
          expect(plannerService.sessionTimes.containsKey('session-1'), isFalse,
              reason: 'a failed move must not rewrite the original session');
        });

        test('returns failure when scheduledTime is invalid in reschedule',
            () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': 'bad-date',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('returns failure when rescheduleLesson throws', () async {
          plannerService.throwOnReschedule = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('returns failure when rescheduleLesson returns Result.failure', () async {
          plannerService.rescheduleShouldFail = true;
          plannerService.sessionTimes['session-1'] =
              DateTime.now().add(const Duration(days: 1));
          final originalTime = plannerService.sessionTimes['session-1'];
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('reschedule failed result'));
          expect(plannerService.cancelCalled, isFalse,
              reason: 'a failed rebooking must leave the original active');
          expect(plannerService.scheduleCalled, isFalse);
          expect(plannerService.sessionTimes['session-1'], equals(originalTime));
        });

        test('reports executed-unconfirmed when the move persisted but '
            'rescheduleLesson still failed (reminder failure)', () async {
          plannerService.rescheduleShouldFail = true;
          final target = DateTime.now().add(const Duration(days: 7));
          // The session move was already saved before the reminder failed.
          plannerService.sessionTimes['session-1'] = target;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': target.toIso8601String(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executedUnconfirmed,
              reason: 'a persisted move must never be reported as '
                  'not-executed, or the claim is released and retried');
          expect(plannerService.sessionTimes['session-1'], equals(target));
        });

        test('reports not-executed when the failed move did not persist',
            () async {
          plannerService.rescheduleShouldFail = true;
          // The stored session is somewhere else: nothing moved yet.
          plannerService.sessionTimes['session-1'] =
              DateTime.now().add(const Duration(days: 1));
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime':
                  DateTime.now().add(const Duration(days: 7)).toIso8601String(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('reschedule failed result'));
        });

        test('returns failure when rescheduleLesson reports no move (data false)', () async {
          plannerService.rescheduleResult = false;
          plannerService.sessionTimes['session-1'] =
              DateTime.now().add(const Duration(days: 1));
          final originalTime = plannerService.sessionTimes['session-1'];
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse,
              reason: 'data != true must abort before anything is booked or cancelled');
          expect(plannerService.scheduleCalled, isFalse);
          expect(plannerService.sessionTimes['session-1'], equals(originalTime));
        });

        test('in-place reschedule never books via scheduleLesson (throw tripwire)', () async {
          // scheduleLesson throwing must be irrelevant: the move path never
          // calls it, so the original cannot be lost to a booking failure.
          plannerService.throwOnSchedule = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(plannerService.rescheduleCalled, isTrue);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('propagates failure when scheduleLesson fails for a session-less reschedule', () async {
          plannerService.scheduleShouldFail = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': _futureIso(),
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });
      });

      group('planAdjustment', () {
        test('executes plan adjustment with valid adjustmentFactor', () async {
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.8},
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          expect(orch.regenerateCalled, isTrue);
          expect(orch.lastAdjustmentFactor, 0.8);
        });

        test('returns failure when adjustmentFactor is missing', () async {
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {},
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('returns failure when suggestRegeneration fails', () async {
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          orch.suggestFailure = true;
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.8},
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('suggest failed'));
        });

        test('a null regeneration is not reported as an executed action', () async {
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          orch.suggestReturnsNull = true;
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.8},
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue,
              reason: 'success(null) means nothing changed; the pending '
                  'action must stay pending instead of being completed');
          expect(result.data, isNot(isTrue));
        });

        test('plan adjustment uses the planner student, not the action '
            'payload student (#2044)', () async {
          final action = createAction(
            studentId: 'other-student',
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.8},
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          expect(orch.lastStudentId, equals('student-1'),
              reason: 'regeneration must be scoped to the current student, '
                  'never to a foreign action payload');
        });

        test('executes plan adjustment with zero factor', () async {
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.0},
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          expect(orch.regenerateCalled, isTrue);
          expect(orch.lastAdjustmentFactor, 0.0);
        });

        test('activates the regenerated plan instead of discarding it (#2374)',
            () async {
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          final regenerated = orch.regeneratedPlan!;
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.8},
          );

          final result = await executor.execute(action);

          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.lastActivePlanId, regenerated.planId,
              reason: 'the regenerated plan must be made active, not dropped');
        });

        test('returns failure without activating when regeneration yields '
            'no plan (#2374)', () async {
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          orch.regeneratedPlan = null;
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.8},
          );

          final result = await executor.execute(action);

          expect(result.isFailure, isTrue);
          expect(plannerService.lastActivePlanId, isNull);
        });

        test('returns failure when activating the regenerated plan fails '
            '(#2374)', () async {
          plannerService.activateShouldFail = true;
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.8},
          );

          final result = await executor.execute(action);

          expect(result.isFailure, isTrue);
          expect(result.error, contains('activate failed'));
          expect(plannerService.lastActivePlanId, isNull,
              reason: 'a failed activation must not be reported as applied');
        });
      });

      group('createPlan', () {
        PendingActionModel createPlanAction({
          Object? args,
          bool includeArgs = true,
          String expectedActivePlanId = '',
        }) {
          return createAction(
            actionType: 'createPlan',
            topicTitle: 'Mathematics',
            payload: {
              'tool': 'create_plan',
              if (includeArgs)
                'args': args ??
                    {
                      'course': 'Mathematics',
                      'daysValue': 7,
                      'hoursValue': 2,
                      'replaceExisting': false,
                    },
              'expectedActivePlanId': expectedActivePlanId,
              'activePlanAtProposal': expectedActivePlanId,
            },
          );
        }

        test('a confirmed replacement deletes the plan it replaces', () async {
          final result = await executor.execute(createPlanAction(
            args: {
              'course': 'Mathematics',
              'daysValue': 7,
              'hoursValue': 2,
              'replaceExisting': true,
            },
            expectedActivePlanId: 'old-plan',
          ));

          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.deletedPlanIds, ['old-plan']);
        });

        test('keeps the existing plan when not asked to replace it', () async {
          await executor.execute(
            createPlanAction(expectedActivePlanId: 'old-plan'),
          );

          expect(plannerService.deletedPlanIds, isEmpty);
        });

        test('executes the confirmed proposal through generatePlan', () async {
          final result = await executor.execute(createPlanAction());

          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.generatePlanCallCount, equals(1));
          expect(plannerService.lastGenerateCourse, equals('Mathematics'));
          expect(plannerService.lastGenerateDaysValue, equals(7));
          expect(plannerService.lastGenerateHoursValue, equals(2));
        });

        test('parses stringified numbers from the stored args', () async {
          final result = await executor.execute(createPlanAction(args: {
            'course': 'Mathematics',
            'daysValue': '7',
            'hoursValue': '3',
          }));

          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.lastGenerateDaysValue, equals(7));
          expect(plannerService.lastGenerateHoursValue, equals(3));
        });

        test('applies the default hours when the stored args omit it',
            () async {
          final result = await executor.execute(createPlanAction(args: {
            'course': 'Mathematics',
            'daysValue': 7,
          }));

          expect(result.data, ActionExecutionOutcome.executed);
          expect(plannerService.lastGenerateHoursValue, equals(2));
        });

        test('returns success false when generatePlan yields no plan',
            () async {
          plannerService.generatePlanReturnsNull = true;
          final result = await executor.execute(createPlanAction());

          expect(result.isSuccess, isTrue);
          expect(result.data, ActionExecutionOutcome.notExecuted);
          expect(plannerService.generatePlanCallCount, equals(1));
        });

        test('returns failure when generatePlan fails', () async {
          plannerService.generatePlanShouldFail = true;
          final result = await executor.execute(createPlanAction());

          expect(result.isFailure, isTrue);
          expect(result.error, contains('generate plan failure'));
        });

        test('returns failure when generatePlan throws', () async {
          plannerService.throwOnGeneratePlan = true;
          final result = await executor.execute(createPlanAction());

          expect(result.isFailure, isTrue);
        });

        test('returns failure without generating when args are missing',
            () async {
          final result =
              await executor.execute(createPlanAction(includeArgs: false));

          expect(result.isFailure, isTrue);
          expect(plannerService.generatePlanCallCount, equals(0));
        });

        test('returns failure without generating when args are not a map',
            () async {
          final result = await executor.execute(createPlanAction(args: 'nope'));

          expect(result.isFailure, isTrue);
          expect(plannerService.generatePlanCallCount, equals(0));
        });

        for (final invalid in <Map<String, dynamic>>[
          {'course': '', 'daysValue': 7, 'hoursValue': 2},
          {'course': 'Mathematics', 'daysValue': 0, 'hoursValue': 2},
          {'course': 'Mathematics', 'daysValue': 366, 'hoursValue': 2},
          {'course': 'Mathematics', 'daysValue': 7, 'hoursValue': 0},
          {'course': 'Mathematics', 'daysValue': 7, 'hoursValue': 25},
        ]) {
          test('returns failure without generating for invalid args $invalid',
              () async {
            final result = await executor.execute(createPlanAction(args: invalid));

            expect(result.isFailure, isTrue);
            expect(plannerService.generatePlanCallCount, equals(0));
          });
        }
      });
    });
  });
}
