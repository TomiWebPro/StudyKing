import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/services/action_executor.dart';
import 'package:studyking/features/planner/services/planner_service.dart';

class _OrderFakePlanner extends PlannerService {
  final List<String> calls = [];
  bool scheduleShouldFail = false;
  bool cancelShouldFail = false;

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
  Future<Result<bool>> cancelLesson(String sessionId) async {
    calls.add('cancel:$sessionId');
    if (cancelShouldFail) return Result.failure('cancel failed');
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
        'scheduledTime': '2026-06-02T14:00:00.000',
        'durationMinutes': 60,
      },
    );

void main() {
  group('ActionExecutor atomic reschedule', () {
    test('schedules before cancelling (rebook-before-cancel ordering)', () async {
      final fake = _OrderFakePlanner();
      final executor = ActionExecutor(plannerService: fake);
      final result = await executor.execute(_rescheduleAction());
      expect(result.isSuccess, isTrue);
      expect(fake.calls, ['schedule', 'cancel:old-1']);
    });

    test('failure-path: schedule failure preserves original (cancel never called)',
        () async {
      final fake = _OrderFakePlanner()..scheduleShouldFail = true;
      final executor = ActionExecutor(plannerService: fake);
      final result = await executor.execute(_rescheduleAction());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('booking failed'));
      // Atomicity: original lesson untouched when re-book fails.
      expect(fake.calls, ['schedule']);
      expect(fake.calls.any((c) => c.startsWith('cancel')), isFalse);
    });

    test('failure-path: invalid payload never cancels original', () async {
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

    test('failure-path: cancel failure after booking surfaces partial failure',
        () async {
      final fake = _OrderFakePlanner()..cancelShouldFail = true;
      final executor = ActionExecutor(plannerService: fake);
      final result = await executor.execute(_rescheduleAction());
      expect(result.isFailure, isTrue);
      expect(result.error, contains('original'));
      expect(fake.calls, ['schedule', 'cancel:old-1']);
    });
  });
}
