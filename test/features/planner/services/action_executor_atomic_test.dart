import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/services/action_executor.dart';
import 'package:studyking/features/planner/services/planner_service.dart';

class _OrderFakePlanner extends PlannerService {
  final List<String> calls = [];
  bool scheduleShouldFail = false;
  bool rescheduleShouldFail = false;

  _OrderFakePlanner() : super(planOrchestrator: _FakeOrchestrator());

  @override
  Future<Result<bool>> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    int durationMinutes = 30,
  }) async {
    calls.add('schedule');
    if (scheduleShouldFail) return Result.failure('booking failed');
    return Result.success(true);
  }

  @override
  Future<Result<bool>> rescheduleLesson({
    required String sessionId,
    required DateTime newStartTime,
    int durationMinutes = defaultSessionDurationMinutes,
    DateTime? expectedStartTime,
  }) async {
    calls.add('reschedule:$sessionId');
    if (rescheduleShouldFail) return Result.failure('move failed');
    return Result.success(true);
  }
}

class _FakeOrchestrator extends PlanAdherenceOrchestrator {
  _FakeOrchestrator() : super();
}

PendingActionModel _rescheduleAction() => PendingActionModel(
      id: 'a1',
      studentId: 's1',
      actionType: 'reschedule',
      topicTitle: 'Algebra',
      payload: {
        'sessionId': 'old-1',
        'topicId': 't1',
        'subjectId': 'sub1',
        'scheduledTime':
            DateTime.now().add(const Duration(days: 2)).toIso8601String(),
        'durationMinutes': 60,
      },
    );

void main() {
  group('ActionExecutor atomic reschedule', () {
    test('moves the lesson in place through one atomic reschedule', () async {
      final fake = _OrderFakePlanner();
      final executor = ActionExecutor(plannerService: fake);
      final result = await executor.execute(_rescheduleAction());
      expect(result.isSuccess, isTrue);
      expect(result.data, ActionExecutionOutcome.executed);
      // In-place move: no separate booking + cancel that could lose the
      // original or duplicate the lesson on retry.
      expect(fake.calls, ['reschedule:old-1']);
    });

    test('failure-path: move failure preserves original (no cancel, no rebook)',
        () async {
      final fake = _OrderFakePlanner()..rescheduleShouldFail = true;
      final executor = ActionExecutor(plannerService: fake);
      final result = await executor.execute(_rescheduleAction());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('move failed'));
      // Atomicity: the original lesson is never cancelled or re-booked when
      // the in-place move fails.
      expect(fake.calls, ['reschedule:old-1']);
    });

    test('failure-path: invalid payload never touches the original', () async {
      final fake = _OrderFakePlanner();
      final executor = ActionExecutor(plannerService: fake);
      final bad = PendingActionModel(
        id: 'a2',
        studentId: 's1',
        actionType: 'reschedule',
        topicTitle: 'Algebra',
        payload: {
          'sessionId': 'old-1',
          // missing topicId/subjectId/scheduledTime
        },
      );
      final result = await executor.execute(bad);
      expect(result.isFailure, isTrue);
      expect(fake.calls, isEmpty);
    });

    test('legacy payload without session id books once and never cancels',
        () async {
      final fake = _OrderFakePlanner();
      final executor = ActionExecutor(plannerService: fake);
      final legacy = PendingActionModel(
        id: 'a3',
        studentId: 's1',
        actionType: 'reschedule',
        topicTitle: 'Algebra',
        payload: {
          'topicId': 't1',
          'subjectId': 'sub1',
          'scheduledTime':
              DateTime.now().add(const Duration(days: 2)).toIso8601String(),
          'durationMinutes': 60,
        },
      );
      final result = await executor.execute(legacy);
      expect(result.isSuccess, isTrue);
      expect(fake.calls, ['schedule']);
    });
  });
}
