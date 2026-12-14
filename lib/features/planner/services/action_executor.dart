import 'package:studyking/core/data/models/session_model.dart';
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
    // Mentor-produced reschedules carry the id on the action itself while the
    // payload may also hold it; resolve both before mutating anything.
    final sessionId =
        action.sessionId ?? action.payload['sessionId'] as String?;
    final topicId = action.payload['topicId'] as String?;
    final subjectId = action.payload['subjectId'] as String?;
    final topicTitle = action.topicTitle;
    final scheduledTimeStr = action.payload['scheduledTime'] as String?;

    // Validate the full replacement before touching the original session.
    if (topicId == null ||
        topicId.isEmpty ||
        subjectId == null ||
        subjectId.isEmpty ||
        scheduledTimeStr == null) {
      _logger.w(
        'Missing required fields for reschedule action: '
        'topicId=$topicId, subjectId=$subjectId, scheduledTime=$scheduledTimeStr',
      );
      return Result.failure('Missing required fields for reschedule action');
    }

    final scheduledTime = DateTime.tryParse(scheduledTimeStr);
    if (scheduledTime == null) {
      _logger.w('Invalid scheduledTime for reschedule action: $scheduledTimeStr');
      return Result.failure('Invalid scheduledTime: $scheduledTimeStr');
    }

    final durationMinutes =
        (action.payload['durationMinutes'] as num?)?.toInt() ?? 30;

    // Snapshot the original so it can be restored if the replacement fails.
    Session? original;
    if (sessionId != null) {
      final originalResult = await _plannerService.getSession(sessionId);
      original = originalResult.data;
      if (originalResult.isFailure || original == null) {
        _logger.w(
          'Cannot reschedule missing session $sessionId; aborting without booking',
        );
        return Result.failure(
          'Original session $sessionId not found; reschedule aborted',
        );
      }
      try {
        final cancelResult = await _plannerService.cancelLesson(sessionId);
        if (cancelResult.isFailure) {
          _logger.w('Failed to cancel lesson $sessionId: ${cancelResult.error}');
          return Result.failure(cancelResult.error);
        }
        if (!(cancelResult.data ?? false)) {
          _logger.w(
            'Cancel reported no change for lesson $sessionId; '
            'aborting reschedule without booking',
          );
          return Result.failure(
            'Could not cancel session $sessionId; reschedule aborted',
          );
        }
      } catch (e) {
        _logger.w('Failed to cancel lesson $sessionId', e);
        return Result.failure(e.toString());
      }
    }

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
        await _restoreOriginal(original);
        return Result.failure(result.error);
      }
      if (!(result.data ?? false)) {
        _logger.w('Replacement booking reported no change; restoring original');
        await _restoreOriginal(original);
      }
      return Result.success(result.data ?? false);
    } catch (e) {
      _logger.w('Failed to schedule lesson during reschedule', e);
      await _restoreOriginal(original);
      return Result.failure(e.toString());
    }
  }

  /// Re-saves a snapshot taken before a destructive reschedule so a failed
  /// replacement never silently loses the original lesson. Best-effort: a
  /// failed restore is logged loudly and still surfaces the booking failure.
  Future<void> _restoreOriginal(Session? original) async {
    if (original == null) return;
    try {
      final restoreResult = await _plannerService.sessionRepo.save(
        original.id,
        original,
      );
      if (restoreResult.isFailure) {
        _logger.w(
          'Failed to restore original session ${original.id} '
          'after failed reschedule',
          restoreResult.error,
        );
      }
    } catch (e) {
      _logger.w(
        'Failed to restore original session ${original.id} '
        'after failed reschedule',
        e,
      );
    }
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
