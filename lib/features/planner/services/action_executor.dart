import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'planner_service.dart';

/// Outcome of executing a pending action.
///
/// The pending-action claim may only be released ([notExecuted]) when no
/// side effect happened. Once an action executed, a retry would repeat its
/// side effects, so a missing confirmation must end in
/// [executedUnconfirmed] instead of a release.
enum ActionExecutionOutcome {
  /// Nothing was changed; the claim can safely be released for a retry.
  notExecuted,

  /// The action's side effects completed.
  executed,

  /// The side effects happened but their confirmation (e.g. re-arming the
  /// lesson reminder) failed: the claim must never be released.
  executedUnconfirmed,
}

class ActionExecutor {
  static final Logger _logger = const Logger('ActionExecutor');

  final PlannerService _plannerService;

  ActionExecutor({
    required PlannerService plannerService,
  }) : _plannerService = plannerService;

  Future<Result<ActionExecutionOutcome>> execute(
      PendingActionModel action) async {
    try {
      switch (action.actionType) {
        case 'schedule':
          return await _executeSchedule(action);
        case 'reschedule':
          return await _executeReschedule(action);
        case 'planAdjustment':
          return await _executePlanAdjustment(action);
        case 'createPlan':
          return await _executeCreatePlan(action);
        case 'toolChange':
          final apply = _plannerService.applyToolChange;
          if (apply == null) {
            _logger.w('No tools to apply action ${action.id} with');
            return Result.failure(null);
          }
          return await apply(action);
        default:
          _logger.w('Unknown action type: ${action.actionType}');
          return Result.failure('Unknown action type: ${action.actionType}');
      }
    } catch (e) {
      _logger.w('Failed to execute action', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<ActionExecutionOutcome>> _executeSchedule(
      PendingActionModel action) async {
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

    // A pending proposal can be accepted long after it was recorded: never
    // book a lesson in the past. The agent tool rejects past times at
    // proposal time, but the student may confirm the action hours later.
    if (!scheduledTime.isAfter(DateTime.now())) {
      _logger.w('Schedule action ${action.id} scheduledTime is not in the future: $scheduledTimeStr');
      return Result.failure('scheduledTime must be in the future: $scheduledTimeStr');
    }

    // The proposal can be accepted long after it was recorded: the topic may
    // have been deleted (or moved to another subject) meanwhile. Re-validate
    // it here, before booking, so accepting a stale action can never book a
    // lesson for a ghost topic (the tool checked this at proposal time only).
    final topicResult = await _plannerService.topicRepository.get(topicId);
    if (topicResult.isFailure) {
      _logger.w(
        'Schedule action ${action.id} could not verify topicId=$topicId',
        topicResult.error,
      );
      return Result.failure(
        'Could not verify topic $topicId: '
        '${topicResult.error ?? 'topic read failed'}',
      );
    }
    final topic = topicResult.data;
    if (topic == null) {
      _logger.w(
        'Schedule action ${action.id} references unknown topicId=$topicId',
      );
      return Result.failure('Unknown topicId: $topicId');
    }
    if (topic.subjectId != subjectId) {
      _logger.w(
        'Schedule action ${action.id} subject mismatch: topicId=$topicId '
        'belongs to ${topic.subjectId}, payload says $subjectId',
      );
      return Result.failure(
        'subjectId $subjectId does not match topic $topicId',
      );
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
        _logger.w('Failed to schedule lesson: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data == true
          ? ActionExecutionOutcome.executed
          : ActionExecutionOutcome.notExecuted);
    } catch (e) {
      _logger.w('Failed to schedule lesson', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<ActionExecutionOutcome>> _executeReschedule(
      PendingActionModel action) async {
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

    // The start the proposal was based on (#363): rescheduleLesson refuses to
    // move a session whose start changed or that was completed/cancelled in
    // the meantime. Absent only on legacy actions, which skip the match check.
    final originalSessionStartStr =
        action.payload['originalSessionStart'] as String?;
    DateTime? originalSessionStart;
    if (originalSessionStartStr != null && originalSessionStartStr.isNotEmpty) {
      originalSessionStart = DateTime.tryParse(originalSessionStartStr);
      if (originalSessionStart == null) {
        _logger.w('Invalid originalSessionStart for reschedule action ${action.id}: $originalSessionStartStr');
        return Result.failure(
          'Invalid originalSessionStart: $originalSessionStartStr',
        );
      }
    }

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
          expectedStartTime: originalSessionStart,
        );
        if (result.isFailure) {
          _logger.w('Failed to reschedule lesson $sessionId: ${result.error}');
          // rescheduleLesson persists the moved session BEFORE it touches
          // the OS reminder, so this failure can happen after the move
          // (#3783): the old alarm could not be cancelled and the new one
          // could not be armed. Decide from the observed session state,
          // never from the error string: when the session is already at the
          // requested time the side effect happened, so report
          // executed-unconfirmed instead of letting the caller release the
          // claim for a second execution.
          final sessionResult = await _plannerService.getSession(sessionId);
          final moved = sessionResult.data;
          if (sessionResult.isSuccess &&
              moved != null &&
              moved.startTime.isAtSameMomentAs(scheduledTime)) {
            _logger.w(
              'Reschedule of $sessionId is persisted at '
              '${scheduledTime.toIso8601String()} but reported '
              '"${result.error}"; marking executed-unconfirmed so it '
              'cannot run twice',
            );
            return Result.success(
                ActionExecutionOutcome.executedUnconfirmed);
          }
          return Result.failure(result.error);
        }
        if (result.data != true) {
          _logger.w('rescheduleLesson did not move lesson $sessionId (data=${result.data}); leaving the original untouched');
          return Result.failure('Failed to reschedule lesson $sessionId');
        }
        return Result.success(ActionExecutionOutcome.executed);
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
      return Result.success(result.data == true
          ? ActionExecutionOutcome.executed
          : ActionExecutionOutcome.notExecuted);
    } catch (e) {
      _logger.w('Failed to schedule lesson during reschedule', e);
      return Result.failure(e.toString());
    }
  }

  /// Executes a plan-creation proposal the student explicitly accepted in the
  /// Planner UI. Plan identity is reconciled by
  /// [PlannerService.acceptPendingAction] right before this runs: this method
  /// is only reachable from that UI-confirm path, never from an agent tool
  /// result (create_plan has no consumable confirmation token).
  Future<Result<ActionExecutionOutcome>> _executeCreatePlan(
      PendingActionModel action) async {
    final storedArgs = action.payload['args'];
    if (storedArgs is! Map) {
      _logger.w('Missing args for createPlan action ${action.id}');
      return Result.failure('Missing args for createPlan action');
    }
    final args = storedArgs.map((key, value) => MapEntry(key.toString(), value));
    final course = args['course']?.toString().trim() ?? '';
    final daysValue = _asInt(args['daysValue']);
    final hoursValue = _asInt(args['hoursValue']) ?? 2;
    if (course.isEmpty ||
        daysValue == null ||
        daysValue < 1 ||
        daysValue > 365 ||
        hoursValue < 1 ||
        hoursValue > 24) {
      _logger.w(
        'Invalid args for createPlan action ${action.id}: '
        'course=$course days=$daysValue hours=$hoursValue',
      );
      return Result.failure('Invalid args for createPlan action');
    }

    try {
      final result = await _plannerService.generatePlan(
        course: course,
        daysValue: daysValue,
        hoursValue: hoursValue,
      );
      if (result.isFailure) {
        _logger.w(
          'Failed to create plan for action ${action.id}: ${result.error}',
        );
        return Result.failure(result.error);
      }
      final replacedPlanId = action.payload['expectedActivePlanId']?.toString();
      if (result.data != null &&
          args['replaceExisting'] == true &&
          replacedPlanId != null &&
          replacedPlanId.isNotEmpty) {
        // Only after the replacement is saved. A failed delete is logged, not
        // reported: retrying the action would generate yet another plan.
        final deleted = await _plannerService.deletePlan(replacedPlanId);
        if (deleted.isFailure) {
          _logger.w(
            'Created the new plan for action ${action.id} but could not '
            'delete the replaced one: ${deleted.error}',
          );
        }
      }
      return Result.success(result.data != null
          ? ActionExecutionOutcome.executed
          : ActionExecutionOutcome.notExecuted);
    } catch (e) {
      _logger.w('Failed to create plan for action ${action.id}', e);
      return Result.failure(e.toString());
    }
  }

  /// Payload values survive Hive round-trips as JSON scalars, so a number may
  /// arrive as an int, a double or a numeric string.
  static int? _asInt(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  Future<Result<ActionExecutionOutcome>> _executePlanAdjustment(
      PendingActionModel action) async {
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
      // active (#2374, #1944): reporting success while discarding it would
      // tell the student the adjustment was applied when nothing changed.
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
      return Result.success(ActionExecutionOutcome.executed);
    } catch (e) {
      _logger.w('Failed to suggest regeneration', e);
      return Result.failure(e.toString());
    }
  }
}
