import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that creates a new study plan, replacing the active plan.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// Creating a plan persists it and activates it (`PlannerService.generatePlan`
/// -> `_persistGeneratedPlan` sets the active plan id), so this tool never
/// commits on its own:
///
/// 1. The first call validates the request and records it as a
///    [PendingActionModel] bound to the plan the student was shown
///    (`expectedActivePlanId`). Nothing is persisted to the plan store.
/// 2. The proposal appears in the Planner UI (Pending Actions), where only the
///    student's explicit tap can accept it.
/// 3. `PlannerService.acceptPendingAction` re-reads the active plan before
///    executing and rejects the action when it changed, so a confirmed
///    replacement can never replace a different plan.
///
/// The tool result never carries a consumable confirmation token: a model-only
/// loop cannot confirm its own proposal (issue #166 / #2781).
///
/// When an active plan already exists, creating a new one would replace it:
/// the call is refused unless the caller explicitly passes
/// `replaceExisting=true`, so a replacement can never slip through as a plain
/// create.
class CreatePlanTool extends AgentTool {
  static final Logger _logger = const Logger('CreatePlanTool');

  static const int minDays = 1;
  static const int maxDays = 365;
  static const int minHours = 1;
  static const int maxHours = 24;

  final PlannerService _plannerService;
  final String _localeName;
  final PendingActionRepository _pendingActionRepo;

  CreatePlanTool({
    required PlannerService plannerService,
    required String localeName,
    PendingActionRepository? pendingActionRepo,
  })  : _plannerService = plannerService,
        _localeName = localeName,
        _pendingActionRepo = pendingActionRepo ?? PendingActionRepository();

  @override
  String get name => 'create_plan';

  @override
  String get description =>
      'Create a learning plan or roadmap for a course over a specified number of days. '
      'Call this only when the student explicitly asks to create a plan or roadmap. '
      'Do NOT call it for mere mentions of plans, questions about planning, '
      'negations, or hypotheticals. '
      'Creating a plan also makes it the active plan, replacing any existing '
      'active plan. IMPORTANT: this tool never creates the plan itself. It '
      'records the proposal as a pending action that the student must confirm '
      'themselves in the Planner UI (Pending Actions) — there is no token you '
      'can use to confirm it yourself. Present the proposed course/duration to '
      'the student and tell them to confirm it in the Planner. If an active '
      'plan already exists, the call also requires replaceExisting=true before '
      'it will even propose the replacement. Never claim a plan was created.';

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
    // replaced. Read that pointer before proposing anything: a read failure
    // must never fall through to an ungated create, and the proposal is bound
    // to this exact plan id.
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
          'to confirm it in the Planner UI.';
      _logger.w(message);
      return {
        'success': false,
        'error': message,
        'message': message,
        'existingPlanId': existingPlanId,
      };
    }

    final studentId = _plannerService.studentId;
    if (studentId.isEmpty) {
      _logger.w(
        'create_plan could not resolve the student id; refusing to propose',
      );
      return {
        'success': false,
        'error': l10n.toolCreatePlanFail,
        'message': l10n.toolCreatePlanFail,
      };
    }

    // The normalized proposal actually executed on confirmation: parsed
    // integers and defaults made explicit.
    final proposalArgs = <String, dynamic>{
      'course': course,
      'daysValue': daysValue,
      'hoursValue': hoursValue,
      'replaceExisting': replaceExisting,
    };

    final initResult = await _pendingActionRepo.init();
    if (initResult.isFailure) {
      _logger.w(
        'create_plan could not open the pending-action store: ${initResult.error}',
      );
      return {
        'success': false,
        'error': initResult.error ?? l10n.toolCreatePlanFail,
        'message': l10n.toolCreatePlanFail,
      };
    }

    // Never queue the same proposal twice: a chatty model re-calling the tool
    // must not flood the student with duplicate pending actions.
    final pendingResult = await _pendingActionRepo.getPending(studentId);
    if (pendingResult.isFailure) {
      _logger.w(
        'create_plan could not read pending actions: ${pendingResult.error}',
      );
      return {
        'success': false,
        'error': pendingResult.error ?? l10n.toolCreatePlanFail,
        'message': l10n.toolCreatePlanFail,
      };
    }
    PendingActionModel? action;
    for (final candidate in pendingResult.data ?? const <PendingActionModel>[]) {
      final payload = candidate.payload;
      if (candidate.actionType == PendingActionType.createPlan.name &&
          payload['expectedActivePlanId']?.toString() == existingPlanId &&
          _sameProposalArgs(payload['args'], proposalArgs)) {
        action = candidate;
        break;
      }
    }

    if (action == null) {
      action = PendingActionModel(
        // Not a bare timestamp: two proposals in one clock tick would share
        // an id and the second would overwrite the first.
        id: IdGenerator.generate('create_plan'),
        studentId: studentId,
        actionType: PendingActionType.createPlan.name,
        topicTitle: course,
        payload: {
          'tool': name,
          'args': proposalArgs,
          // The plan the student was shown this proposal would replace.
          // Reconciled at confirmation time by acceptPendingAction.
          'expectedActivePlanId': existingPlanId,
          // The active plan observed when the proposal was recorded (audit;
          // equal to expectedActivePlanId because both come from one read).
          'activePlanAtProposal': existingPlanId,
        },
      );
      final createResult = await _pendingActionRepo.create(action);
      if (createResult.isFailure) {
        _logger.w(
          'create_plan failed to record the pending action: ${createResult.error}',
        );
        return {
          'success': false,
          'error': createResult.error ?? l10n.toolCreatePlanFail,
          'message': l10n.toolCreatePlanFail,
        };
      }
    }

    return {
      'success': false,
      'requiresConfirmation': true,
      'pendingActionId': action.id,
      'proposal': proposalArgs,
      if (hasExistingPlan) 'existingPlanId': existingPlanId,
      // LLM-facing invariant English per AGENTS.md (prompts/tool notes may
      // stay in `en`); the model paraphrases this for the student.
      'message':
          'No plan has been created. The proposal was recorded as a pending '
          'action${hasExistingPlan ? ' (it will replace the active plan "$existingPlanId" only if that plan is still active when the student confirms)' : ''}. '
          'Ask the student to open the Planner and confirm it under Pending '
          'Actions. You cannot confirm it yourself: there is no token to '
          're-call this tool with. Never claim a plan was created before the '
          'student confirms.',
    };
  }

  static bool _sameProposalArgs(Object? stored, Map<String, dynamic> proposal) {
    if (stored is! Map) return false;
    final storedMap = stored.map((key, value) => MapEntry(key.toString(), value));
    if (storedMap.length != proposal.length) return false;
    for (final entry in proposal.entries) {
      if (storedMap[entry.key] != entry.value) return false;
    }
    return true;
  }
}
