import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that creates a new study plan, replacing the active plan.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// Creating a plan persists it and activates it (`PlannerService.generatePlan`
/// -> `_persistGeneratedPlan` sets the active plan id), so — like every
/// sibling plan-mutation tool — this tool never commits on its first call:
///
/// 1. The first call validates the request and returns `requiresConfirmation`
///    plus a one-time `confirmationToken`. Nothing is persisted.
/// 2. The model presents the proposed plan and asks the student to confirm.
/// 3. Only a second call with the same arguments plus that token creates it.
///
/// When an active plan already exists, creating a new one would replace it:
/// the call is refused unless the caller explicitly passes
/// `replaceExisting=true` (which is itself part of the confirmed proposal),
/// so a replacement can never slip through as a plain create.
///
/// The token is single-use and bound to the exact arguments, so a stale or
/// edited proposal can never be applied with an earlier token.
class CreatePlanTool extends AgentTool {
  static final Logger _logger = const Logger('CreatePlanTool');

  static const int minDays = 1;
  static const int maxDays = 365;
  static const int minHours = 1;
  static const int maxHours = 24;

  final PlannerService _plannerService;
  final String _localeName;
  final ConfirmationGate _gate;

  CreatePlanTool({
    required PlannerService plannerService,
    required String localeName,
    ConfirmationGate? confirmationGate,
  })  : _plannerService = plannerService,
        _localeName = localeName,
        _gate = confirmationGate ?? ConfirmationGate();

  @override
  String get name => 'create_plan';

  @override
  String get description =>
      'Create a learning plan or roadmap for a course over a specified number of days. '
      'Call this only when the student explicitly asks to create a plan or roadmap. '
      'Do NOT call it for mere mentions of plans, questions about planning, '
      'negations, or hypotheticals. '
      'Creating a plan also makes it the active plan, replacing any existing '
      'active plan. IMPORTANT: the first call only creates a proposal and '
      'returns requiresConfirmation=true plus a confirmationToken; it does NOT '
      'create or activate any plan. Present the proposed course/duration to '
      'the student and ask them to explicitly confirm. Only after the student '
      'agrees, call this tool again with the SAME arguments plus the returned '
      'confirmationToken. If an active plan already exists, the call also '
      'requires replaceExisting=true before it will even propose the '
      'replacement. Never claim a plan was created before the confirmation '
      'call succeeds.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'course': {'type': 'string', 'description': 'Course name'},
      'daysValue': {
        'type': 'integer',
        'description': 'Number of days for plan (1-365)',
        'minimum': minDays,
        'maximum': maxDays,
      },
      'hoursValue': {
        'type': 'integer',
        'description': 'Hours per day (1-24)',
        'default': 2,
        'minimum': minHours,
        'maximum': maxHours,
      },
      'replaceExisting': {
        'type': 'boolean',
        'default': false,
        'description':
            'Set to true only to replace the existing active plan with this '
            'new plan. Required before the tool will propose a plan while an '
            'active plan exists; omit it (or false) when there is no active '
            'plan or the active plan must be kept.',
      },
      'confirmationToken': {
        'type': 'string',
        'description':
            'The confirmationToken returned by the first (proposal) call. '
            'Provide it only after the student has explicitly confirmed the '
            'exact proposal. Omit it to create a proposal.',
      },
    },
    'required': ['course', 'daysValue'],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final daysValue = AgentTool.intArg(args, 'daysValue');
    final hoursValue = AgentTool.intArg(args, 'hoursValue') ?? 2;
    if (daysValue == null || daysValue < minDays || daysValue > maxDays) {
      _logger.w(
        'create_plan rejected daysValue=$daysValue (must be $minDays-$maxDays)',
      );
      return {
        'success': false,
        'error':
            'daysValue parameter is required and must be between $minDays and $maxDays days (got $daysValue)',
      };
    }
    if (hoursValue < minHours || hoursValue > maxHours) {
      _logger.w(
        'create_plan rejected hoursValue=$hoursValue (must be $minHours-$maxHours)',
      );
      return {
        'success': false,
        'error':
            'hoursValue must be between $minHours and $maxHours hours per day (got $hoursValue)',
      };
    }

    final course = args['course']?.toString().trim() ?? '';
    if (course.isEmpty) {
      _logger.w('create_plan rejected empty course');
      return {
        'success': false,
        'error': 'course parameter is required and must not be empty',
      };
    }

    final replaceExisting = args['replaceExisting'] == true ||
        (args['replaceExisting']?.toString().normalized ?? '') == 'true';

    // Creating a plan activates it, so an existing active plan would be
    // replaced. Read that pointer before proposing or applying anything: a
    // read failure must never fall through to an ungated create.
    final activeResult = await _plannerService.getActivePlanId();
    if (activeResult.isFailure) {
      _logger.w(
        'create_plan could not read the active plan id: ${activeResult.error}',
      );
      return {
        'success': false,
        'error': activeResult.error ?? l10n.toolCreatePlanFail,
        'message': l10n.toolCreatePlanFail,
      };
    }
    final existingPlanId = activeResult.data?.trim() ?? '';
    final hasExistingPlan = existingPlanId.isNotEmpty;

    if (hasExistingPlan && !replaceExisting) {
      final message =
          'An active plan already exists ("$existingPlanId"). Creating a new '
          'plan would replace it. Nothing was created. If the student wants '
          'to replace the active plan, call create_plan again with '
          'replaceExisting=true to propose the new plan, then ask the student '
          'to explicitly confirm before confirming with the token.';
      _logger.w(message);
      return {
        'success': false,
        'error': message,
        'message': message,
        'existingPlanId': existingPlanId,
      };
    }

    // The normalized proposal actually executed below: parsed integers and
    // defaults made explicit. The confirmation token is bound to THIS map
    // (proposed and consumed alike), so confirming succeeds even when the
    // model re-sends numbers as strings or omits hoursValue.
    final proposalArgs = <String, dynamic>{
      'course': course,
      'daysValue': daysValue,
      'hoursValue': hoursValue,
      'replaceExisting': replaceExisting,
    };

    final token = args['confirmationToken']?.toString().trim() ?? '';
    if (token.isEmpty) {
      final newToken = _gate.propose(proposalArgs);
      return {
        'success': false,
        'requiresConfirmation': true,
        'confirmationToken': newToken,
        'proposal': proposalArgs,
        if (hasExistingPlan) 'existingPlanId': existingPlanId,
        // LLM-facing invariant English per AGENTS.md (prompts/tool notes may
        // stay in `en`); the model paraphrases this for the student.
        'message':
            'No plan has been created yet. Present this proposal to the '
            'student${hasExistingPlan ? ' (it will replace the active plan "$existingPlanId")' : ''} '
            'and ask them to explicitly confirm. Only after they agree, call '
            'create_plan again with the same arguments plus '
            'confirmationToken "$newToken". In agent mode no automatic '
            'confirmation dialog appears, so the chat message itself must ask '
            'for confirmation.',
      };
    }

    if (!_gate.consume(token, proposalArgs)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, or does '
            'not match these arguments. Nothing was created. Present the '
            'proposal again (call create_plan without a token) and ask the '
            'student to confirm.',
      };
    }

    final result = await _plannerService.generatePlan(
      course: course,
      daysValue: daysValue,
      hoursValue: hoursValue,
    );
    if (result.isFailure) {
      _logger.w('create_plan generatePlan failed: ${result.error}');
    }
    final plan = result.data;

    return {
      'success': plan != null,
      'planId': plan?.planId ?? '',
      'totalDays': plan?.dailyPlans.length ?? 0,
      'message': plan != null
          ? l10n.toolCreatePlanResult(course, daysValue)
          : l10n.toolCreatePlanFail,
    };
  }
}
