import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that proposes a new learning plan and — only after the student
/// explicitly confirms in the app UI — generates and activates it.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// Generating a plan persists it and makes it the active plan
/// (`PlannerService.generatePlan` → `_persistGeneratedPlan` → `setActivePlanId`),
/// so the tool never generates on its first invocation:
///
/// 1. The first call validates the request and returns `requiresConfirmation`
///    plus a one-time `confirmationToken`. Nothing is persisted and the
///    active plan id is untouched.
/// 2. The model presents the proposed plan and asks the student to confirm.
/// 3. The student taps Confirm in the app UI, which calls [confirmProposal].
/// 4. Only then may the tool be called again with the same arguments plus
///    that token; only then is [PlannerService.generatePlan] invoked.
///
/// The token is single-use, bound to the exact arguments, and unusable until
/// the student confirms it in the UI — a token echoed back by the model in
/// the same agent turn commits nothing.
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
      'Propose a learning plan or roadmap for a course over a specified number of days. '
      'IMPORTANT: the first call only creates a proposal and returns '
      'requiresConfirmation=true plus a confirmationToken; it does NOT create '
      'or activate any plan. Present the proposed course, duration and daily '
      'hours to the student and ask them to explicitly confirm in the app UI. '
      'A token you echo back yourself never creates anything: the student must '
      'tap Confirm first, and only then may this tool be called again with the '
      'SAME arguments plus the returned confirmationToken. Never claim a plan '
      'was created before the confirmation call succeeds.';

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
      'confirmationToken': {
        'type': 'string',
        'description':
            'The confirmationToken returned by the first (proposal) call. '
            'It becomes usable only after the student taps Confirm in the '
            'app UI. Never pass a token the student has not confirmed; '
            'omit it to create a proposal.',
      },
    },
    'required': ['course', 'daysValue'],
  };

  /// Records an explicit student confirmation performed OUTSIDE the agent
  /// loop (a UI tap on the proposal card). Returns `true` when [token] names
  /// a live pending proposal. Model tool calls must never invoke this; only
  /// the presentation layer calls it in response to a real user gesture.
  bool confirmProposal(String token) => _gate.confirm(token.trim());

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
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

    final l10n = lookupAppLocalizations(Locale(_localeName));
    final course = args['course']?.toString() ?? '';
    final proposal = <String, dynamic>{
      'course': course,
      'daysValue': daysValue,
      'hoursValue': hoursValue,
    };

    final token = args['confirmationToken']?.toString().trim() ?? '';
    if (token.isEmpty) {
      final newToken = _gate.propose(proposal);
      return {
        'success': false,
        'requiresConfirmation': true,
        'confirmationToken': newToken,
        'proposal': proposal,
        // LLM-facing invariant English per AGENTS.md (prompts/tool notes may
        // stay in `en`); the model paraphrases this for the student.
        'message':
            'No plan has been created or activated. Present this proposal to '
            'the student ("$course" over $daysValue days, $hoursValue hours '
            'per day) and ask them to explicitly confirm in the app UI. A '
            'token you echo back yourself never creates anything; only after '
            'the student taps Confirm may you call create_plan again with the '
            'same arguments plus confirmationToken "$newToken".',
      };
    }

    if (!_gate.consume(token, proposal)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, does '
            'not match these arguments, or was never confirmed by the student '
            'in the app UI. No plan was created or activated. Present the '
            'proposal again (call create_plan without a token) and ask the '
            'student to confirm.',
      };
    }

    final result = await _plannerService.generatePlan(
      course: args['course'] as String,
      daysValue: daysValue,
      hoursValue: hoursValue,
    );
    final plan = result.data;

    if (plan == null) {
      _logger.w('create_plan confirmed but the planner returned no plan');
    }

    return {
      'success': plan != null,
      'planId': plan?.planId ?? '',
      'totalDays': plan?.dailyPlans.length ?? 0,
      'message': plan != null
          ? l10n.toolCreatePlanResult(args['course'] as String, daysValue)
          : l10n.toolCreatePlanFail,
    };
  }
}
