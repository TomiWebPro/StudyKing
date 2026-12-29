import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that changes an existing study plan.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// Changing daily pace, extending the plan or redistributing missed workload
/// rewrites the student's commitments, so the tool never commits on its first
/// invocation:
///
/// 1. The first call validates the request and returns `requiresConfirmation`
///    plus a one-time `confirmationToken`. Nothing is persisted.
/// 2. The model presents the proposed change and asks the student to confirm.
/// 3. Only a second call with the same arguments plus that token applies it.
///
/// The token is single-use and bound to the exact arguments, so a stale or
/// edited proposal can never be applied with an earlier token.
class ModifyPlanTool extends AgentTool {
  static final Logger _logger = const Logger('ModifyPlanTool');

  static const Set<String> _actions = {
    'adjust_pace',
    'extend',
    'redistribute',
    'change_targets',
    'change_syllabus_target',
  };

  /// Per-subject daily hours range accepted by
  /// [PlannerService.updateSyllabusGoalHours] (it clamps to 1..8).
  static const int minSyllabusHours = 1;
  static const int maxSyllabusHours = 8;

  static const int minExtendDays = 1;
  static const int maxExtendDays = 365;

  final PlannerService _plannerService;
  final String _localeName;
  final ConfirmationGate _gate;

  /// Invoked after this tool successfully mutates the active plan, so plan-
  /// scoped UI providers (the planner progress card, #2122) can recompute
  /// instead of serving stale data.
  final void Function()? onPlanChanged;

  ModifyPlanTool({
    required PlannerService plannerService,
    required String localeName,
    ConfirmationGate? confirmationGate,
    this.onPlanChanged,
  })  : _plannerService = plannerService,
        _localeName = localeName,
        _gate = confirmationGate ?? ConfirmationGate();

  @override
  String get name => 'modify_plan';

  @override
  String get description =>
      'Modify an existing study plan: adjust daily pace, extend or shorten duration, redistribute missed workload, change daily targets, or change one subject\'s daily hours in a multi-subject plan. '
      'Call this only when the student explicitly asks to change their plan. '
      'Do NOT call it for mere mentions of the plan, questions about it, '
      'negations, or hypotheticals. '
      'IMPORTANT: the first call only creates a proposal and returns '
      'requiresConfirmation=true plus a confirmationToken; it does NOT change '
      'anything. Present the proposed change to the student and ask them to '
      'explicitly confirm. Only after the student agrees, call this tool again '
      'with the SAME arguments plus the returned confirmationToken. Never claim '
      'the plan was changed before the confirmation call succeeds.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'action': {
            'type': 'string',
            'enum': [
              'adjust_pace',
              'extend',
              'redistribute',
              'change_targets',
              'change_syllabus_target',
            ],
            'description': 'What modification to perform',
          },
          'planId': {
            'type': 'string',
            'description':
                'Plan ID (omit to use the current active plan). If provided, '
                'it must match the active plan; otherwise the call fails '
                'without changing any plan. This tool only modifies the '
                'active plan.',
          },
          'newTargetMinutesPerDay': {
            'type': 'integer',
            'description': 'For adjust_pace: new daily target in minutes '
                '(${PlannerService.minPaceMinutesPerDay}-'
                '${PlannerService.maxPaceMinutesPerDay})',
            'minimum': PlannerService.minPaceMinutesPerDay,
            'maximum': PlannerService.maxPaceMinutesPerDay,
          },
          'extendDays': {
            'type': 'integer',
            'description': 'For extend: number of days to add (1-365)',
            'minimum': minExtendDays,
            'maximum': maxExtendDays,
          },
          'missedMinutes': {
            'type': 'integer',
            'description':
                'For redistribute: total minutes of missed work to redistribute',
          },
          'redistributionStrategy': {
            'type': 'string',
            'enum': ['next_3_days', 'all_remaining'],
            'default': 'next_3_days',
            'description': 'For redistribute: how to spread the missed workload',
          },
          'newDailyQuestions': {
            'type': 'integer',
            'description': 'For change_targets: new daily question target',
          },
          'newDailyMinutes': {
            'type': 'integer',
            'description': 'For change_targets: new daily minute target '
                '(${PlannerService.minPaceMinutesPerDay}-'
                '${PlannerService.maxPaceMinutesPerDay})',
            'minimum': PlannerService.minPaceMinutesPerDay,
            'maximum': PlannerService.maxPaceMinutesPerDay,
          },
          'subjectId': {
            'type': 'string',
            'description':
                'For change_syllabus_target: the subject whose daily hours '
                'should change (must be one of the plan\'s syllabus goals).',
          },
          'targetHoursPerDay': {
            'type': 'integer',
            'minimum': minSyllabusHours,
            'maximum': maxSyllabusHours,
            'description':
                'For change_syllabus_target: new hours per day for that '
                'subject (1-8). Other subjects keep their own hours.',
          },
          'confirmationToken': {
            'type': 'string',
            'description':
                'The confirmationToken returned by the first (proposal) call. '
                'Provide it only after the student has explicitly confirmed the '
                'exact proposal. Omit it to create a proposal.',
          },
        },
        'required': ['action'],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final action = args['action']?.toString();
    final l10n = lookupAppLocalizations(Locale(_localeName));

    if (action == null || !_actions.contains(action)) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanInvalidAction,
      };
    }

    final validationFailure = _validateRequest(action, args, l10n);
    if (validationFailure != null) {
      return validationFailure;
    }

    // Every action mutates the active plan via PlannerService, so resolve
    // that plan (and honour an explicit planId) before proposing or applying
    // anything. A mismatched planId must never silently modify the active
    // plan, and with no active plan there is nothing to modify.
    final resolved = await _resolveActivePlan(args, l10n);
    if (resolved.failure != null) {
      return resolved.failure!;
    }
    final activePlan = resolved.plan!;

    // A subject-scoped change must name a subject that exists in the plan
    // before a proposal is created: proposing a change that can never apply
    // would make the student confirm a no-op.
    if (action == 'change_syllabus_target') {
      final subjectId = args['subjectId']?.toString().trim() ?? '';
      final goal = activePlan.syllabusGoals
          .where((g) => g.subjectId == subjectId)
          .firstOrNull;
      if (goal == null) {
        final message = l10n.toolModifyPlanNoSyllabusGoal(subjectId);
        _logger.w('modify_plan change_syllabus_target: $message');
        return {
          'success': false,
          'message': message,
          'error': message,
          'planId': activePlan.planId,
          'subjectId': subjectId,
          'availableSubjectIds':
              activePlan.syllabusGoals.map((g) => g.subjectId).toList(),
        };
      }
    }

    final token = args['confirmationToken']?.toString().trim() ?? '';
    // Bind the confirmation to the plan the student was shown (#2120): the
    // token fingerprint includes the planId, so a token proposed for one plan
    // can never be matched while another plan is active. Args without a
    // planId are normalised to the active one; the displayed proposal carries
    // it too, so echoing the proposal back still confirms.
    final boundArgs = Map<String, dynamic>.from(args)
      ..remove('confirmationToken');
    final requestedPlanId = boundArgs['planId']?.toString().trim() ?? '';
    if (requestedPlanId.isEmpty) {
      boundArgs['planId'] = activePlan.planId;
    }
    if (token.isEmpty) {
      final newToken = _gate.propose(boundArgs);
      return {
        'success': false,
        'requiresConfirmation': true,
        'confirmationToken': newToken,
        'planId': activePlan.planId,
        'proposal': Map<String, dynamic>.from(boundArgs),
        // LLM-facing invariant English per AGENTS.md (prompts/tool notes may
        // stay in `en`); the model paraphrases this for the student.
        'message':
            'No plan change has been applied. Present this proposed change to '
            'the student and ask them to explicitly confirm. Only after they '
            'agree, call modify_plan again with the same arguments plus '
            'confirmationToken "$newToken". In agent mode no automatic '
            'confirmation dialog appears, so the chat message itself must ask '
            'for confirmation.',
      };
    }

    if (!_gate.consume(token, boundArgs)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'Student confirmation is required and the token could not be '
            'used: it is unknown, expired, already used, does not match these '
            'arguments, or it was minted in this same turn. Nothing was '
            'changed. Present the proposal to the student and wait for their '
            'reply confirming it before calling modify_plan again.',
      };
    }

    // Re-resolve after consuming the token: if the active plan changed since
    // the proposal, never apply the change to a different plan.
    final resolvedAfterConfirm = await _resolveActivePlan(args, l10n);
    if (resolvedAfterConfirm.failure != null) {
      return resolvedAfterConfirm.failure!;
    }
    final confirmedPlanId = boundArgs['planId'].toString();
    final activePlanAfter = resolvedAfterConfirm.plan!;
    if (activePlanAfter.planId != confirmedPlanId) {
      final message =
          'The active plan changed since this proposal was shown (proposed '
          'for "$confirmedPlanId", now "$activePlanAfter.planId"). Nothing '
          'was changed. Present the proposal again for the current plan and '
          'ask the student to confirm.';
      _logger.w(message);
      return {
        'success': false,
        'requiresConfirmation': true,
        'planId': activePlanAfter.planId,
        'message': message,
      };
    }

    try {
      switch (action) {
        case 'adjust_pace':
          return await _adjustPace(args, l10n);
        case 'extend':
          return await _extendPlan(args, l10n);
        case 'redistribute':
          return await _redistribute(args, l10n);
        case 'change_targets':
          return await _changeTargets(args, l10n);
        case 'change_syllabus_target':
          return await _changeSyllabusTarget(args, l10n);
        default:
          return {
            'success': false,
            'message': l10n.toolModifyPlanInvalidAction,
          };
      }
    } catch (e) {
      _logger.w('modify_plan_tool failed', e);
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
      };
    }
  }

  /// Loads the active plan and, when the caller supplied a `planId`, checks
  /// it matches that plan. Returns a failure map (nothing changed) when there
  /// is no active plan or the requested planId targets a different plan.
  Future<({Map<String, dynamic>? failure, PersonalLearningPlan? plan})>
      _resolveActivePlan(
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) async {
    final requestedPlanId = args['planId']?.toString().trim() ?? '';
    final result = await _plannerService.loadExistingPlan();
    if (result.isFailure) {
      _logger.w(
        'modify_plan could not load the active plan: ${result.error}',
      );
      return (
        failure: {
          'success': false,
          'message': l10n.toolModifyPlanError,
          'error': result.error ?? l10n.toolModifyPlanError,
          if (requestedPlanId.isNotEmpty) 'requestedPlanId': requestedPlanId,
        },
        plan: null,
      );
    }
    final plan = result.data;
    if (plan == null) {
      _logger.w(
        'modify_plan found no active plan (requestedPlanId: $requestedPlanId)',
      );
      return (
        failure: {
          'success': false,
          'message': l10n.toolModifyPlanNoPlan,
          'error': l10n.toolModifyPlanNoPlan,
          if (requestedPlanId.isNotEmpty) 'requestedPlanId': requestedPlanId,
        },
        plan: null,
      );
    }
    if (requestedPlanId.isNotEmpty && requestedPlanId != plan.planId) {
      final message =
          'planId "$requestedPlanId" does not match the active plan '
          '"${plan.planId}". Nothing was changed; modify_plan only modifies '
          'the active plan.';
      _logger.w(message);
      return (
        failure: {
          'success': false,
          'message': message,
          'error': message,
          'requestedPlanId': requestedPlanId,
          'planId': plan.planId,
        },
        plan: plan,
      );
    }
    return (failure: null, plan: plan);
  }

  /// Rejects malformed requests before the student is asked to confirm a change
  /// the tool could never apply.
  Map<String, dynamic>? _validateRequest(
    String action,
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) {
    Map<String, dynamic>? requirePositive(String key) {
      final value = AgentTool.intArg(args, key);
      if (value == null || value <= 0) {
        return {
          'success': false,
          'message': l10n.toolModifyPlanMissingParam(key),
        };
      }
      return null;
    }

    Map<String, dynamic>? requireRange(
      String key,
      int min,
      int max,
    ) {
      final value = AgentTool.intArg(args, key);
      if (value == null || value <= 0) {
        return {
          'success': false,
          'message': l10n.toolModifyPlanMissingParam(key),
        };
      }
      if (value < min || value > max) {
        final message =
            '$key must be between $min and $max (got $value).';
        _logger.w('modify_plan rejected $message');
        return {
          'success': false,
          'message': message,
          'error': message,
        };
      }
      return null;
    }

    switch (action) {
      case 'adjust_pace':
        return requireRange(
          'newTargetMinutesPerDay',
          PlannerService.minPaceMinutesPerDay,
          PlannerService.maxPaceMinutesPerDay,
        );
      case 'extend':
        return requireRange('extendDays', minExtendDays, maxExtendDays);
      case 'redistribute':
        return requirePositive('missedMinutes');
      case 'change_targets':
        final minutes = AgentTool.intArg(args, 'newDailyMinutes');
        final questions = AgentTool.intArg(args, 'newDailyQuestions');
        if ((minutes == null || minutes <= 0) &&
            (questions == null || questions <= 0)) {
          return {
            'success': false,
            'message': l10n.toolModifyPlanMissingParam(
              'newDailyMinutes or newDailyQuestions',
            ),
          };
        }
        if (minutes != null && minutes > 0) {
          return requireRange(
            'newDailyMinutes',
            PlannerService.minPaceMinutesPerDay,
            PlannerService.maxPaceMinutesPerDay,
          );
        }
        return null;
      case 'change_syllabus_target':
        final subjectId = args['subjectId']?.toString().trim() ?? '';
        if (subjectId.isEmpty) {
          return {
            'success': false,
            'message': l10n.toolModifyPlanMissingParam('subjectId'),
          };
        }
        return requireRange(
          'targetHoursPerDay',
          minSyllabusHours,
          maxSyllabusHours,
        );
      default:
        return {
          'success': false,
          'message': l10n.toolModifyPlanInvalidAction,
        };
    }
  }

  Future<Map<String, dynamic>> _adjustPace(
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) async {
    final newTargetMinutes = AgentTool.intArg(args, 'newTargetMinutesPerDay');
    if (newTargetMinutes == null || newTargetMinutes <= 0) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanMissingParam('newTargetMinutesPerDay'),
      };
    }

    final beforeResult = await _plannerService.loadExistingPlan();
    final before = beforeResult.data;
    if (beforeResult.isFailure || before == null) {
      _logger.w(
        'modify_plan adjust_pace has no plan to adjust: ${beforeResult.error}',
      );
      return {
        'success': false,
        'message': beforeResult.isFailure
            ? l10n.toolModifyPlanError
            : l10n.toolModifyPlanNoPlan,
        'error': beforeResult.error ?? l10n.toolModifyPlanNoPlan,
      };
    }
    if (before.targetMinutesPerDay <= 0) {
      final message =
          'Active plan "${before.planId}" has an invalid current daily '
          'target (${before.targetMinutesPerDay}); pace cannot be adjusted.';
      _logger.w(message);
      return {
        'success': false,
        'message': message,
        'error': message,
        'planId': before.planId,
      };
    }

    final result = await _plannerService.adjustPace(newTargetMinutes.toDouble());
    if (!result.isSuccess) {
      _logger.w('modify_plan adjustPace failed: ${result.error}');
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
        'error': result.error ?? l10n.toolModifyPlanError,
        'planId': before.planId,
      };
    }

    // Only claim success against the target actually persisted, read back
    // from the reloaded plan — a success Result alone proves nothing was
    // written (the service previously returned success(null) for no-ops).
    final planResult = await _plannerService.loadExistingPlan();
    final plan = planResult.data;
    if (planResult.isFailure || plan == null) {
      _logger.w(
        'modify_plan adjust_pace could not reload plan after adjustment: '
        '${planResult.error}',
      );
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
        'error': planResult.error ?? l10n.toolModifyPlanNoPlan,
        'planId': before.planId,
      };
    }
    final persistedTarget = plan.targetMinutesPerDay.round();
    if (persistedTarget != newTargetMinutes) {
      final message =
          'Pace adjustment was not persisted: active plan "${plan.planId}" '
          'still targets $persistedTarget minutes per day.';
      _logger.w(message);
      return {
        'success': false,
        'message': message,
        'error': message,
        'planId': plan.planId,
      };
    }

    onPlanChanged?.call();
    return {
      'success': true,
      'planId': plan.planId,
      'newTargetMinutesPerDay': persistedTarget,
      'totalDays': plan.dailyPlans.length,
      'message': l10n.toolModifyPlanPaceAdjusted(persistedTarget),
    };
  }

  Future<Map<String, dynamic>> _extendPlan(
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) async {
    final extendDays = AgentTool.intArg(args, 'extendDays');
    if (extendDays == null || extendDays <= 0) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanMissingParam('extendDays'),
      };
    }
    if (extendDays < minExtendDays || extendDays > maxExtendDays) {
      final message =
          'extendDays must be between $minExtendDays and $maxExtendDays '
          '(got $extendDays).';
      _logger.w('modify_plan rejected $message');
      return {
        'success': false,
        'message': message,
        'error': message,
      };
    }

    final planResult = await _plannerService.loadExistingPlan();
    // A failed load is NOT "no plan" (failure-as-empty): report the read
    // failure instead of steering the caller into creating a fresh plan.
    if (planResult.isFailure) {
      _logger.w(
        'modify_plan extend could not load the active plan: '
        '${planResult.error}',
      );
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
        'error': planResult.error ?? l10n.toolModifyPlanError,
      };
    }
    final plan = planResult.data;
    if (plan == null) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanNoPlan,
      };
    }

    final result = await _plannerService.extendPlan(extendDays);
    if (!result.isSuccess) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
      };
    }

    final newTotalDays = plan.dailyPlans.length + extendDays;

    onPlanChanged?.call();
    return {
      'success': true,
      'planId': plan.planId,
      'previousDays': plan.dailyPlans.length,
      'addedDays': extendDays,
      'newTotalDays': newTotalDays,
      'message': l10n.toolModifyPlanExtended(extendDays, newTotalDays),
    };
  }

  Future<Map<String, dynamic>> _redistribute(
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) async {
    final missedMinutes = AgentTool.intArg(args, 'missedMinutes');
    if (missedMinutes == null || missedMinutes <= 0) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanMissingParam('missedMinutes'),
      };
    }

    final strategyStr = args['redistributionStrategy'] as String? ?? 'next_3_days';
    final strategy = strategyStr == 'all_remaining' ? 'all' : 'days:3';

    final planResult = await _plannerService.loadExistingPlan();
    final plan = planResult.data;
    if (planResult.isFailure || plan == null) {
      return {
        'success': false,
        'message': planResult.isFailure
            ? l10n.toolModifyPlanError
            : l10n.toolModifyPlanNoPlan,
        'error': planResult.error ?? l10n.toolModifyPlanNoPlan,
      };
    }

    final result = await _plannerService.redistributeMissedWorkload(
      missedMinutes,
      strategy: strategy,
    );
    if (!result.isSuccess) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
        'error': result.error ?? l10n.toolModifyPlanError,
        'planId': plan.planId,
      };
    }

    onPlanChanged?.call();
    return {
      'success': true,
      'planId': plan.planId,
      'missedMinutes': missedMinutes,
      'strategy': strategyStr,
      'message': l10n.toolModifyPlanRedistributed(missedMinutes, strategyStr),
    };
  }

  Future<Map<String, dynamic>> _changeTargets(
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) async {
    final newDailyMinutes = AgentTool.intArg(args, 'newDailyMinutes');
    final newDailyQuestions = AgentTool.intArg(args, 'newDailyQuestions');

    if ((newDailyMinutes == null || newDailyMinutes <= 0) &&
        (newDailyQuestions == null || newDailyQuestions <= 0)) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanMissingParam(
          'newDailyMinutes or newDailyQuestions',
        ),
      };
    }

    final beforeResult = await _plannerService.loadExistingPlan();
    var plan = beforeResult.data;
    if (beforeResult.isFailure || plan == null) {
      return {
        'success': false,
        'message': beforeResult.isFailure
            ? l10n.toolModifyPlanError
            : l10n.toolModifyPlanNoPlan,
        'error': beforeResult.error ?? l10n.toolModifyPlanNoPlan,
      };
    }

    // Snapshot of the plan as persisted before this combined change. The
    // minutes half is written first, so a failed questions half must restore
    // this snapshot instead of leaving half the change applied (#2844).
    final snapshot = plan;

    if (newDailyMinutes != null && newDailyMinutes > 0) {
      if (plan.targetMinutesPerDay <= 0) {
        final message =
            'Active plan "${plan.planId}" has an invalid current daily '
            'target (${plan.targetMinutesPerDay}); targets cannot be changed.';
        _logger.w(message);
        return {
          'success': false,
          'message': message,
          'error': message,
          'planId': plan.planId,
        };
      }
      final result = await _plannerService.adjustPace(newDailyMinutes.toDouble());
      if (!result.isSuccess) {
        _logger.w('modify_plan change_targets adjustPace failed: ${result.error}');
        return {
          'success': false,
          'message': l10n.toolModifyPlanError,
          'error': result.error ?? l10n.toolModifyPlanError,
          'planId': plan.planId,
        };
      }
      final afterResult = await _plannerService.loadExistingPlan();
      final after = afterResult.data;
      if (afterResult.isFailure || after == null) {
        return {
          'success': false,
          'message': afterResult.isFailure
              ? l10n.toolModifyPlanError
              : l10n.toolModifyPlanNoPlan,
          'error': afterResult.error ?? l10n.toolModifyPlanNoPlan,
          'planId': plan.planId,
        };
      }
      plan = after;
      if (plan.targetMinutesPerDay.round() != newDailyMinutes) {
        final message =
            'Daily minute target was not persisted: active plan '
            '"${plan.planId}" still targets '
            '${plan.targetMinutesPerDay.round()} minutes per day.';
        _logger.w(message);
        return {
          'success': false,
          'message': message,
          'error': message,
          'planId': plan.planId,
        };
      }
    }

    if (newDailyQuestions != null && newDailyQuestions > 0) {
      // Persist the question target for real (#1864): a questions-only
      // request previously performed no write at all yet reported success,
      // and adjustPace above only rescales questions proportionally to the
      // minutes change. Applied after the minutes path so the requested
      // value wins exactly, then verified by reloading the stored plan —
      // success is reported only when the stored plan matches.
      final result =
          await _plannerService.updateTargetQuestionsPerDay(newDailyQuestions);
      if (!result.isSuccess) {
        _logger.w(
          'modify_plan change_targets updateTargetQuestionsPerDay failed: '
          '${result.error}',
        );
        return _rollBackMinutesHalf(
          snapshot: snapshot,
          newDailyMinutes: newDailyMinutes,
          failureMessage: l10n.toolModifyPlanError,
          failureReason: result.error ?? l10n.toolModifyPlanError,
        );
      }
      final afterResult = await _plannerService.loadExistingPlan();
      final after = afterResult.data;
      if (afterResult.isFailure || after == null) {
        // Both writes already reported success, so a rollback could undo a
        // change that actually landed. Report the unverifiable state
        // truthfully instead of claiming nothing changed.
        final message =
            'Both target writes reported success but the updated plan could '
            'not be reloaded to verify them; the change may already be '
            'applied. ${afterResult.error ?? l10n.toolModifyPlanNoPlan}';
        _logger.w(message);
        return {
          'success': false,
          'unverified': true,
          'message': message,
          'error': afterResult.error ?? l10n.toolModifyPlanNoPlan,
          'planId': plan.planId,
        };
      }
      plan = after;
      if (plan.targetQuestionsPerDay != newDailyQuestions) {
        final message =
            'Daily question target was not persisted: active plan '
            '"${plan.planId}" still targets '
            '${plan.targetQuestionsPerDay} questions per day.';
        _logger.w(message);
        return _rollBackMinutesHalf(
          snapshot: snapshot,
          newDailyMinutes: newDailyMinutes,
          failureMessage: message,
          failureReason: message,
        );
      }
    }

    onPlanChanged?.call();
    return {
      'success': true,
      'planId': plan.planId,
      'newDailyMinutes': newDailyMinutes ?? plan.targetMinutesPerDay.round(),
      'newDailyQuestions': newDailyQuestions ?? plan.targetQuestionsPerDay,
      'message': l10n.toolModifyPlanTargetsChanged,
    };
  }

  /// Undoes the already-persisted minutes half of a combined change whose
  /// questions half failed (#2844). With no minutes requested there is
  /// nothing to undo. If the rollback itself fails, the result names the half
  /// that stayed persisted instead of reporting a clean failure.
  Future<Map<String, dynamic>> _rollBackMinutesHalf({
    required PersonalLearningPlan snapshot,
    required int? newDailyMinutes,
    required String failureMessage,
    required String failureReason,
  }) async {
    if (newDailyMinutes == null) {
      return {
        'success': false,
        'message': failureMessage,
        'error': failureReason,
        'planId': snapshot.planId,
      };
    }

    final rollback = await _plannerService.restorePlan(snapshot);
    if (!rollback.isSuccess) {
      _logger.w(
        'modify_plan change_targets could not roll back the persisted '
        'minutes target $newDailyMinutes for plan ${snapshot.planId}',
        rollback.error,
      );
      final message =
          'The daily minute target was changed to $newDailyMinutes but the '
          'rest of the change failed and could not be rolled back '
          '(${rollback.error ?? 'rollback failed'}). The plan keeps the new '
          'minute target.';
      return {
        'success': false,
        'partialSuccess': true,
        'persisted': {'newDailyMinutes': newDailyMinutes},
        'message': message,
        'error': failureReason,
        'planId': snapshot.planId,
      };
    }

    _logger.w(
      'modify_plan change_targets rolled back the minutes target to '
      '${snapshot.targetMinutesPerDay.round()} after the rest of the change '
      'failed',
    );
    return {
      'success': false,
      'rolledBack': true,
      'message': failureMessage,
      'error': failureReason,
      'planId': snapshot.planId,
    };
  }

  /// Changes ONE subject's daily hours in a multi-subject plan via
  /// [PlannerService.updateSyllabusGoalHours]. The other subjects' goals are
  /// left untouched by the service, which only rewrites the matching goal.
  Future<Map<String, dynamic>> _changeSyllabusTarget(
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) async {
    final subjectId = args['subjectId']?.toString().trim() ?? '';
    final hours = AgentTool.intArg(args, 'targetHoursPerDay');
    if (subjectId.isEmpty || hours == null || hours <= 0) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanMissingParam(
          'subjectId or targetHoursPerDay',
        ),
      };
    }

    final beforeResult = await _plannerService.loadExistingPlan();
    final before = beforeResult.data;
    if (beforeResult.isFailure || before == null) {
      return {
        'success': false,
        'message': beforeResult.isFailure
            ? l10n.toolModifyPlanError
            : l10n.toolModifyPlanNoPlan,
        'error': beforeResult.error ?? l10n.toolModifyPlanNoPlan,
      };
    }
    final goal = before.syllabusGoals
        .where((g) => g.subjectId == subjectId)
        .firstOrNull;
    if (goal == null) {
      final message = l10n.toolModifyPlanNoSyllabusGoal(subjectId);
      _logger.w('modify_plan change_syllabus_target: $message');
      return {
        'success': false,
        'message': message,
        'error': message,
        'planId': before.planId,
        'subjectId': subjectId,
        'availableSubjectIds':
            before.syllabusGoals.map((g) => g.subjectId).toList(),
      };
    }

    final result =
        await _plannerService.updateSyllabusGoalHours(subjectId, hours.toDouble());
    if (!result.isSuccess) {
      _logger.w(
        'modify_plan change_syllabus_target failed: ${result.error}',
      );
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
        'error': result.error ?? l10n.toolModifyPlanError,
        'planId': before.planId,
        'subjectId': subjectId,
      };
    }

    // Report success only against the persisted goal, read back from the
    // reloaded plan: a successful Result alone does not prove the stored
    // goal changed (the service clamps and rescales).
    final afterResult = await _plannerService.loadExistingPlan();
    final after = afterResult.data;
    final persistedGoal = after?.syllabusGoals
        .where((g) => g.subjectId == subjectId)
        .firstOrNull;
    if (afterResult.isFailure || after == null || persistedGoal == null) {
      final message = l10n.toolModifyPlanError;
      _logger.w(
        'modify_plan change_syllabus_target could not reload plan: '
        '${afterResult.error}',
      );
      return {
        'success': false,
        'message': message,
        'error': afterResult.error ?? message,
        'planId': before.planId,
        'subjectId': subjectId,
      };
    }
    if (persistedGoal.targetHoursPerDay != hours) {
      final message =
          'Syllabus target was not persisted: "${persistedGoal.subjectTitle}" '
          'still targets ${persistedGoal.targetHoursPerDay} hour(s) per day.';
      _logger.w(message);
      return {
        'success': false,
        'message': message,
        'error': message,
        'planId': after.planId,
        'subjectId': subjectId,
      };
    }

    return {
      'success': true,
      'planId': after.planId,
      'subjectId': subjectId,
      'subjectTitle': persistedGoal.subjectTitle,
      'targetHoursPerDay': persistedGoal.targetHoursPerDay,
      'targetMinutesPerDay': after.targetMinutesPerDay.round(),
      'message': l10n.toolModifyPlanSyllabusTargetChanged(
        persistedGoal.subjectTitle,
        persistedGoal.targetHoursPerDay,
      ),
    };
  }
}
