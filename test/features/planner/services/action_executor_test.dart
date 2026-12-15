import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/action_executor.dart';
import 'package:studyking/features/planner/services/planner_service.dart';

class _FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  bool suggestFailure = false;
  bool regenerateCalled = false;
  double? lastAdjustmentFactor;

  _FakePlanAdherenceOrchestrator() : super();

  @override
  Future<Result<PersonalLearningPlan?>> suggestRegeneration({required String studentId, double? adjustmentFactor}) async {
    regenerateCalled = true;
    lastAdjustmentFactor = adjustmentFactor;
    if (suggestFailure) return Result.failure('suggest failed');
    return Result.success(null);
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

  FakePlannerService()
      : super(
          planOrchestrator: _FakePlanAdherenceOrchestrator(),
        );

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

  Future<bool> suggestPlanRegeneration({
    required String studentId,
    required double adjustmentFactor,
  }) async {
    if (throwOnRegenerate) throw Exception('Regenerate failed');
    regenerateCalled = true;
    lastAdjustmentFactor = adjustmentFactor;
    return regenerateResult;
  }
}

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
    late ActionExecutor executor;

    setUp(() {
      plannerService = FakePlannerService();
      executor = ActionExecutor(plannerService: plannerService);
    });

    group('execute', () {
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
              'scheduledTime': '2026-06-01T10:00:00.000',
              'durationMinutes': 45,
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, isTrue);
          expect(plannerService.scheduleCalled, isTrue);
          expect(plannerService.lastTopicId, 'topic-1');
          expect(plannerService.lastTopicTitle, 'Algebra');
          expect(plannerService.lastSubjectId, 'subject-1');
          expect(plannerService.lastDurationMinutes, 45);
        });

        // Regression (#1586): a stored `Z` ISO time must reach the
        // planner as local time so it lands on the student's local day.
        test('normalizes a UTC scheduledTime to local time', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-07-04T23:30:00Z',
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(plannerService.lastScheduledTime, isNotNull);
          expect(plannerService.lastScheduledTime!.isUtc, isFalse);
          expect(
            plannerService.lastScheduledTime!.millisecondsSinceEpoch,
            DateTime.utc(2026, 7, 4, 23, 30).millisecondsSinceEpoch,
          );
        });

        test('uses default duration when not specified', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-01T10:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, isTrue);
          expect(plannerService.lastDurationMinutes, 30);
        });

        test('returns failure when topicId is missing', () async {
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-01T10:00:00.000',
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
              'scheduledTime': '2026-06-01T10:00:00.000',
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

        test('returns success with false when plannerService returns false', () async {
          plannerService.scheduleResult = false;
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-01T10:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, isFalse);
        });

        test('propagates failure when plannerService returns Result.failure', () async {
          plannerService.scheduleShouldFail = true;
          final action = createAction(
            actionType: 'schedule',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-01T10:00:00.000',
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
              'scheduledTime': '2026-06-01T10:00:00.000',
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
              'scheduledTime': '2026-06-02T14:00:00.000',
              'durationMinutes': 45,
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isTrue);
          expect(plannerService.lastDurationMinutes, 45);
        });
      });

      group('reschedule', () {
        test('mentor-created reschedule (sessionId on model) cancels original', () async {
          // Built exactly as MentorScheduleHandler._suggestRescheduleInner
          // builds it: sessionId on the model field, payload without it.
          final action = createAction(
            actionType: 'reschedule',
            topicTitle: 'Algebra',
            sessionId: 'session-1',
            payload: {
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
              'durationMinutes': 45,
              'originalSessionStart': '2026-06-01T10:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, isTrue);
          expect(plannerService.cancelCalled, isTrue);
          expect(plannerService.lastSessionId, 'session-1');
          expect(plannerService.scheduleCalled, isTrue);
          expect(plannerService.lastTopicId, 'topic-1');
          expect(plannerService.lastSubjectId, 'subject-1');
          expect(plannerService.lastDurationMinutes, 45);
        });

        test('model sessionId wins over legacy payload sessionId', () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-model',
            payload: {
              'sessionId': 'session-payload',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(plannerService.cancelCalled, isTrue);
          expect(plannerService.lastSessionId, 'session-model');
        });

        test('invalid replacement data never cancels original (missing topicId)', () async {
          final action = createAction(
            actionType: 'reschedule',
            sessionId: 'session-1',
            payload: {
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
              'durationMinutes': 45,
              'originalSessionStart': '2026-06-01T10:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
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
          expect(plannerService.lastSessionId, isNull);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('invalid replacement data never cancels original (missing subjectId, legacy payload sessionId)', () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('executes reschedule with sessionId, cancels old then schedules new', () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
              'durationMinutes': 60,
            },
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, isTrue);
          expect(plannerService.cancelCalled, isTrue);
          expect(plannerService.lastSessionId, 'session-1');
          expect(plannerService.scheduleCalled, isTrue);
          expect(plannerService.lastDurationMinutes, 60);
        });

        test('returns failure when topicId is missing in reschedule', () async {
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(plannerService.cancelCalled, isFalse);
          expect(plannerService.scheduleCalled, isFalse);
        });

        test('returns failure when scheduledTime is invalid in reschedule', () async {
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

        test('returns failure when cancelLesson throws', () async {
          plannerService.throwOnCancel = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('returns failure when cancelLesson returns Result.failure', () async {
          plannerService.cancelShouldFail = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
          expect(result.error, contains('cancel failed'));
        });

        test('returns failure when scheduleLesson throws in reschedule', () async {
          plannerService.throwOnSchedule = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
            },
          );
          final result = await executor.execute(action);
          expect(result.isFailure, isTrue);
        });

        test('propagates failure when scheduleLesson returns Result.failure in reschedule', () async {
          plannerService.scheduleShouldFail = true;
          final action = createAction(
            actionType: 'reschedule',
            payload: {
              'sessionId': 'session-1',
              'topicId': 'topic-1',
              'subjectId': 'subject-1',
              'scheduledTime': '2026-06-02T14:00:00.000',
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
          expect(result.data, isTrue);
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

        test('executes plan adjustment with zero factor', () async {
          final action = createAction(
            actionType: 'planAdjustment',
            payload: {'adjustmentFactor': 0.0},
          );
          final result = await executor.execute(action);
          expect(result.isSuccess, isTrue);
          expect(result.data, isTrue);
          final orch = plannerService.planOrchestrator as _FakePlanAdherenceOrchestrator;
          expect(orch.regenerateCalled, isTrue);
          expect(orch.lastAdjustmentFactor, 0.0);
        });
      });
    });
  });
}
