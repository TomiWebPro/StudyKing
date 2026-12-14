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
  };

  final PlannerService _plannerService;
  final String _localeName;
  final ConfirmationGate _gate;

  ModifyPlanTool({
    required PlannerService plannerService,
    required String localeName,
    ConfirmationGate? confirmationGate,
  })  : _plannerService = plannerService,
        _localeName = localeName,
        _gate = confirmationGate ?? ConfirmationGate();

  @override
  String get name => 'modify_plan';

  @override
  String get description =>
      'Modify an existing study plan: adjust daily pace, extend or shorten duration, redistribute missed workload, or change daily targets. '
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
            'enum': ['adjust_pace', 'extend', 'redistribute', 'change_targets'],
            'description': 'What modification to perform',
          },
          'planId': {
            'type': 'string',
            'description':
                'Plan ID (omit to use the current active plan). When provided '
                'it must match the active plan or the request is rejected '
                'without changing anything.',
          },
          'newTargetMinutesPerDay': {
            'type': 'integer',
            'description': 'For adjust_pace: new daily target in minutes',
          },
          'extendDays': {
            'type': 'integer',
            'description': 'For extend: number of days to add',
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
            'description': 'For change_targets: new daily minute target',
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

    final token = args['confirmationToken']?.toString().trim() ?? '';
    if (token.isEmpty) {
      // Resolve the plan this proposal would modify so the proposal names
      // it, and fail fast when the caller targets a plan that is not the
      // active one: the planner methods below only ever touch the active
      // plan, so a mismatched planId must never silently proceed.
      String? activePlanId;
      final requestedPlanId = _requestedPlanId(args);
      if (requestedPlanId.isNotEmpty) {
        final planResult = await _plannerService.loadExistingPlan();
        final activePlan = planResult.data;
        if (activePlan == null) {
          return {
            'success': false,
            'message': l10n.toolModifyPlanNoPlan,
          };
        }
        final mismatch = _rejectPlanMismatch(requestedPlanId, activePlan);
        if (mismatch != null) return mismatch;
        activePlanId = activePlan.planId;
      } else {
        try {
          activePlanId =
              (await _plannerService.loadExistingPlan()).data?.planId;
        } catch (e) {
          _logger.w('modify_plan_tool could not resolve active plan', e);
        }
      }
      final newToken = _gate.propose(args);
      return {
        'success': false,
        'requiresConfirmation': true,
        'confirmationToken': newToken,
        'proposal': Map<String, dynamic>.from(args)
          ..remove('confirmationToken'),
        if (activePlanId != null && activePlanId.isNotEmpty)
          'planId': activePlanId,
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

    if (!_gate.consume(token, args)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, or does '
            'not match these arguments. Nothing was changed. Present the '
            'proposal again (call modify_plan without a token) and ask the '
            'student to confirm.',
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

    switch (action) {
      case 'adjust_pace':
        return requirePositive('newTargetMinutesPerDay');
      case 'extend':
        return requirePositive('extendDays');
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
        return null;
      default:
        return {
          'success': false,
          'message': l10n.toolModifyPlanInvalidAction,
        };
    }
  }

  /// The `planId` argument, trimmed; empty when the caller omitted it (which
  /// means "use the current active plan").
  String _requestedPlanId(Map<String, dynamic> args) =>
      args['planId']?.toString().trim() ?? '';

  /// Rejects a `planId` that does not name the active [plan].
  ///
  /// The planner methods backing this tool only ever load and mutate the
  /// active plan, so applying a request that names a different plan would
  /// silently change the wrong plan. Returns `null` when the request may
  /// proceed against [plan]. The message is LLM-facing invariant English
  /// per AGENTS.md (the model paraphrases it for the student).
  Map<String, dynamic>? _rejectPlanMismatch(
    String requested,
    PersonalLearningPlan plan,
  ) {
    if (requested.isEmpty || requested == plan.planId) return null;
    _logger.w(
      'modify_plan_tool rejected planId "$requested": active plan is '
      '"${plan.planId}"; nothing was changed',
    );
    return {
      'success': false,
      'planId': plan.planId,
      'message':
          'The requested planId "$requested" does not match the active plan '
          '"${plan.planId}". Nothing was changed. Omit planId to modify the '
          'active plan, or call again with planId "${plan.planId}".',
    };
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

    final planResult = await _plannerService.loadExistingPlan();
    final plan = planResult.data;
    if (plan == null) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanNoPlan,
      };
    }
    final mismatch = _rejectPlanMismatch(_requestedPlanId(args), plan);
    if (mismatch != null) return mismatch;

    final result = await _plannerService.adjustPace(newTargetMinutes.toDouble());
    if (!result.isSuccess) {
      _logger.w(
        'modify_plan_tool adjust_pace failed: ${result.error ?? 'unknown error'}',
      );
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
      };
    }

    // Echo the persisted target read back from the plan rather than the
    // requested value, so a write that never landed can never be reported
    // as applied.
    final updatedPlan = (await _plannerService.loadExistingPlan()).data;
    final persistedTarget =
        updatedPlan?.targetMinutesPerDay.round() ?? newTargetMinutes;

    return {
      'success': true,
      'planId': updatedPlan?.planId ?? plan.planId,
      'newTargetMinutesPerDay': persistedTarget,
      'totalDays': updatedPlan?.dailyPlans.length ?? plan.dailyPlans.length,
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

    final planResult = await _plannerService.loadExistingPlan();
    final plan = planResult.data;
    if (plan == null) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanNoPlan,
      };
    }
    final mismatch = _rejectPlanMismatch(_requestedPlanId(args), plan);
    if (mismatch != null) return mismatch;

    final result = await _plannerService.extendPlan(extendDays);
    if (!result.isSuccess) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
      };
    }

    final newTotalDays = plan.dailyPlans.length + extendDays;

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
    if (plan == null) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanNoPlan,
      };
    }
    final mismatch = _rejectPlanMismatch(_requestedPlanId(args), plan);
    if (mismatch != null) return mismatch;

    final result = await _plannerService.redistributeMissedWorkload(
      missedMinutes,
      strategy: strategy,
    );
    if (!result.isSuccess) {
      _logger.w(
        'modify_plan_tool redistribute failed: ${result.error ?? 'unknown error'}',
      );
      return {
        'success': false,
        'message': l10n.toolModifyPlanError,
      };
    }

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

    final planResult = await _plannerService.loadExistingPlan();
    final plan = planResult.data;
    if (plan == null) {
      return {
        'success': false,
        'message': l10n.toolModifyPlanNoPlan,
      };
    }
    final mismatch = _rejectPlanMismatch(_requestedPlanId(args), plan);
    if (mismatch != null) return mismatch;

    if (newDailyMinutes != null && newDailyMinutes > 0) {
      final result = await _plannerService.adjustPace(newDailyMinutes.toDouble());
      if (!result.isSuccess) {
        _logger.w(
          'modify_plan_tool change_targets failed: ${result.error ?? 'unknown error'}',
        );
        return {
          'success': false,
          'message': l10n.toolModifyPlanError,
        };
      }
    }

    final updatedPlan = (await _plannerService.loadExistingPlan()).data;

    return {
      'success': true,
      'planId': updatedPlan?.planId ?? plan.planId,
      'newDailyMinutes': newDailyMinutes ??
          updatedPlan?.targetMinutesPerDay.round() ??
          plan.targetMinutesPerDay.round(),
      'newDailyQuestions': newDailyQuestions ??
          updatedPlan?.targetQuestionsPerDay ??
          plan.targetQuestionsPerDay,
      'message': l10n.toolModifyPlanTargetsChanged,
    };
  }
}
