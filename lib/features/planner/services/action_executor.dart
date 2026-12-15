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

    // Validate every replacement field before booking or cancelling
    // anything, so invalid replacement data never loses the original
    // lesson (atomicity: fail fast, no side effects).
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

    // Rebook-before-cancel: reserve the new slot first. If booking fails the
    // original lesson is untouched, so no data loss and no compensating
    // rollback is needed.
    final Result<bool> booked;
    try {
      booked = await _plannerService.scheduleLesson(
        topicId: topicId,
        topicTitle: topicTitle,
        subjectId: subjectId,
        scheduledTime: scheduledTime,
        durationMinutes: durationMinutes,
      );
    } catch (e) {
      _logger.w('Failed to schedule lesson during reschedule', e);
      return Result.failure(e.toString());
    }
    if (booked.isFailure) {
      _logger.w('Failed to schedule lesson during reschedule: ${booked.error}');
      return Result.failure(booked.error);
    }
    if (booked.data == false) {
      _logger.w('Schedule step reported no booking; original lesson preserved');
      return Result.success(false);
    }

    if (sessionId != null) {
      try {
        final cancelResult = await _plannerService.cancelLesson(sessionId);
        if (cancelResult.isFailure) {
          _logger.w(
            'Reschedule partially applied: new lesson booked but failed to cancel $sessionId: ${cancelResult.error}',
          );
          return Result.failure(
            'Rescheduled but failed to cancel original: ${cancelResult.error}',
          );
        }
        if (cancelResult.data == false) {
          _logger.w(
            'Reschedule partially applied: new lesson booked but original $sessionId not found for cancel',
          );
          return Result.failure('Rescheduled but original lesson not found');
        }
      } catch (e) {
        _logger.w('Reschedule partially applied: cancel of $sessionId threw', e);
        return Result.failure(e.toString());
      }
    }

    return Result.success(true);
  }

  Future<Result<bool>> _executePlanAdjustment(PendingActionModel action) async {
    final adjustmentFactor = (action.payload['adjustmentFactor'] as num?)?.toDouble();
    if (adjustmentFactor == null) {
      _logger.w('Missing adjustmentFactor for planAdjustment action');
      return Result.failure('Missing adjustmentFactor for planAdjustment action');
    }

    try {
      final result = await _plannerService.planOrchestrator.suggestRegeneration(
        studentId: action.studentId,
        adjustmentFactor: adjustmentFactor,
      );
      if (result.isFailure) {
        _logger.w('Failed to suggest regeneration: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(true);
    } catch (e) {
      _logger.w('Failed to suggest regeneration', e);
      return Result.failure(e.toString());
    }
  }
}
