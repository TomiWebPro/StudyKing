import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'planner_service.dart';

class ActionExecutor {
  static final Logger _logger = const Logger('ActionExecutor');

  final PlannerService _plannerService;

  ActionExecutor({
    required PlannerService plannerService,
  }) : _plannerService = plannerService;

  Future<Result<bool>> execute(PendingActionModel action) async {
    try {
      switch (action.actionType) {
        case 'schedule':
          return await _executeSchedule(action);
        case 'reschedule':
          return await _executeReschedule(action);
        case 'planAdjustment':
          return await _executePlanAdjustment(action);
        default:
          _logger.w('Unknown action type: ${action.actionType}');
          return Result.failure('Unknown action type: ${action.actionType}');
      }
    } catch (e) {
      _logger.w('Failed to execute action', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> _executeSchedule(PendingActionModel action) async {
    final topicId = action.payload['topicId'] as String?;
    final subjectId = action.payload['subjectId'] as String?;
    final topicTitle = action.topicTitle;
    final scheduledTimeStr = action.payload['scheduledTime'] as String?;

    if (topicId == null || subjectId == null || scheduledTimeStr == null) {
      _logger.w('Missing required fields for schedule action: topicId=$topicId, subjectId=$subjectId, scheduledTime=$scheduledTimeStr');
      return Result.failure('Missing required fields for schedule action');
    }

    final scheduledTime = DateTime.tryParse(scheduledTimeStr);
    if (scheduledTime == null) {
      _logger.w('Invalid scheduledTime for schedule action: $scheduledTimeStr');
      return Result.failure('Invalid scheduledTime: $scheduledTimeStr');
    }

    final durationMinutes = (action.payload['durationMinutes'] as num?)?.toInt() ?? 30;

    try {
      final result = await _plannerService.scheduleLesson(
        topicId: topicId,
        topicTitle: topicTitle,
        subjectId: subjectId,
        scheduledTime: scheduledTime,
        durationMinutes: durationMinutes,
      );
      if (result.isFailure) {
        _logger.w('Failed to schedule lesson: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? false);
    } catch (e) {
      _logger.w('Failed to schedule lesson', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> _executeReschedule(PendingActionModel action) async {
    // Producers (MentorScheduleHandler, long-term memory) store the id on
    // the model field; only legacy rows carry it in the payload.
    final payloadSessionId = action.payload['sessionId'];
    final sessionId = (action.sessionId != null && action.sessionId!.isNotEmpty)
        ? action.sessionId
        : (payloadSessionId is String && payloadSessionId.isNotEmpty
            ? payloadSessionId
            : null);
    final topicId = action.payload['topicId'] as String?;
    final subjectId = action.payload['subjectId'] as String?;
    final topicTitle = action.topicTitle;
    final scheduledTimeStr = action.payload['scheduledTime'] as String?;

    // Validate every replacement field before cancelling anything, so
    // invalid replacement data never loses the original lesson.
    if (topicId == null ||
        topicId.isEmpty ||
        subjectId == null ||
        subjectId.isEmpty ||
        scheduledTimeStr == null ||
        scheduledTimeStr.isEmpty) {
      _logger.w('Missing required fields for reschedule action: topicId=$topicId, subjectId=$subjectId, scheduledTime=$scheduledTimeStr');
      return Result.failure('Missing required fields for reschedule action');
    }

    final scheduledTime = DateTime.tryParse(scheduledTimeStr);
    if (scheduledTime == null) {
      _logger.w('Invalid scheduledTime for reschedule action: $scheduledTimeStr');
      return Result.failure('Invalid scheduledTime: $scheduledTimeStr');
    }

    final durationMinutes = (action.payload['durationMinutes'] as num?)?.toInt() ?? 30;

    // Re-check validity inside the executor, before anything is touched:
    // the replacement must be in the future and must not collide with
    // another lesson (the session being moved is excluded). A stale or
    // edited pending action must never lose the original lesson.
    if (!scheduledTime.isAfter(DateTime.now())) {
      _logger.w('Reschedule action ${action.id} scheduledTime is not in the future: $scheduledTimeStr');
      return Result.failure('scheduledTime must be in the future: $scheduledTimeStr');
    }
    try {
      final conflictResult = await _plannerService.hasSchedulingConflict(
        startTime: scheduledTime,
        durationMinutes: durationMinutes,
        excludeSessionId: sessionId,
      );
      if (conflictResult.isFailure) {
        _logger.w('Failed to check scheduling conflict for reschedule of $sessionId: ${conflictResult.error}');
        return Result.failure(conflictResult.error);
      }
      if (conflictResult.data ?? false) {
        _logger.w('Reschedule of $sessionId to $scheduledTimeStr conflicts with an existing lesson');
        return Result.failure('Reschedule conflicts with an existing lesson');
      }
    } catch (e) {
      _logger.w('Failed to check scheduling conflict for reschedule of $sessionId', e);
      return Result.failure(e.toString());
    }

    if (sessionId != null) {
      // Move the lesson in place through the atomic rescheduleLesson: it
      // runs its daily-cap check (excluding this session) before saving, so
      // a failed rebooking leaves the original lesson active and untouched.
      // The previous cancel-first order could lose the original when the
      // replacement booking failed, and a retry would cancel the same
      // already-cancelled lesson again. An in-place move is also idempotent:
      // retrying an accepted reschedule rewrites the same session, it can
      // never create a duplicate lesson.
      try {
        final result = await _plannerService.rescheduleLesson(
          sessionId: sessionId,
          newStartTime: scheduledTime,
          durationMinutes: durationMinutes,
        );
        if (result.isFailure) {
          _logger.w('Failed to reschedule lesson $sessionId: ${result.error}');
          return Result.failure(result.error);
        }
        if (result.data != true) {
          _logger.w('rescheduleLesson did not move lesson $sessionId (data=${result.data}); leaving the original untouched');
          return Result.failure('Failed to reschedule lesson $sessionId');
        }
        return Result.success(true);
      } catch (e) {
        _logger.w('Failed to reschedule lesson $sessionId', e);
        return Result.failure(e.toString());
      }
    }

    // No original session to move: booking the replacement is the whole
    // reschedule (legacy payloads without a session id).
    try {
      final result = await _plannerService.scheduleLesson(
        topicId: topicId,
        topicTitle: topicTitle,
        subjectId: subjectId,
        scheduledTime: scheduledTime,
        durationMinutes: durationMinutes,
      );
      if (result.isFailure) {
        _logger.w('Failed to schedule lesson during reschedule: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? false);
    } catch (e) {
      _logger.w('Failed to schedule lesson during reschedule', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> _executePlanAdjustment(PendingActionModel action) async {
    final adjustmentFactor = (action.payload['adjustmentFactor'] as num?)?.toDouble();
    if (adjustmentFactor == null) {
      _logger.w('Missing adjustmentFactor for planAdjustment action');
      return Result.failure('Missing adjustmentFactor for planAdjustment action');
    }

    try {
      // Scope regeneration to the planner's current student, never the
      // action payload's student (#2044): a stale/forged action must not
      // regenerate another student's plan.
      final result = await _plannerService.planOrchestrator.suggestRegeneration(
        studentId: _plannerService.studentId,
        adjustmentFactor: adjustmentFactor,
      );
      if (result.isFailure) {
        _logger.w('Failed to suggest regeneration: ${result.error}');
        return Result.failure(result.error);
      }
      final plan = result.data;
      // The regenerated plan is only useful once it is persisted and made
      // active (#2374): reporting success while discarding it would tell
      // the student the adjustment was applied when nothing changed.
      if (plan == null) {
        _logger.w('Regeneration produced no plan; adjustment was not applied');
        return Result.failure('Plan regeneration produced no plan');
      }
      final activateResult = await _plannerService.setActivePlanId(plan.planId);
      if (activateResult.isFailure) {
        _logger.w(
            'Failed to activate regenerated plan ${plan.planId}: ${activateResult.error}');
        return Result.failure(activateResult.error ??
            'Failed to activate regenerated plan ${plan.planId}');
      }
      return Result.success(true);
    } catch (e) {
      _logger.w('Failed to suggest regeneration', e);
      return Result.failure(e.toString());
    }
  }
}
