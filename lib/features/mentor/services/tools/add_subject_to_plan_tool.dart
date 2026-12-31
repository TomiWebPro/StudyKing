import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

/// Agent tool that adds a new subject ([SyllabusGoal]) to the student's existing
/// learning plan by delegating to [PlannerService.addSubjectToPlan].
///
/// Vision Next-Term §3.1 / scenario_longterm_user_accelerates Step 2:
/// > "Student says 'Actually, I want to study Biology instead of Physics.' The
/// > mentor should propose a new subject, preserving mastered topics and
/// > carrying forward relevant plan fragments."
///
/// `addSubjectToPlan` (planner_service.dart:320) merges the new goal into the
/// existing plan: it combines [SyllabusGoal] lists, regenerates via
/// `generatePlanFromSyllabus`, and preserves the plan id and prior date ranges.
/// This tool wraps that method for conversation — the missing link that left the
/// longterm-user scenario Step 2 PARTIAL (no agent tool wrapped
/// addSubjectToPlan, so the mentor could not add a subject from dialogue).
///
/// The tool validates LLM-supplied arguments, builds a [SyllabusGoal], and
/// delegates the merge to [onAddSubject]. In production [onAddSubject] is wired
/// (by the provider) to load the active plan and call
/// `PlannerService.addSubjectToPlan`; in tests it is a recording stub or a fake
/// service. The returned map is LLM-facing (invariant English per AGENTS.md).
///
/// Adding a subject regenerates the whole plan, so — per `agent_must_read.md`
/// §Mentor ("should NOT silently alter schedules or commitments without
/// explicit user confirmation") — the tool only proposes; the merge runs when
/// the student accepts it, and only while the plan it was proposed for is
/// still the active one. See [StudentConfirmedTool].
class AddSubjectToPlanTool extends StudentConfirmedTool {
  static final Logger _logger = const Logger('AddSubjectToPlanTool');

  /// Callback that merges [newGoal] into the active plan. In production this
  /// loads the existing plan via `PlannerService.loadExistingPlan` and calls
  /// `PlannerService.addSubjectToPlan`; in tests it is a recording stub or a
  /// fake service. Returns the merged [PersonalLearningPlan] on success.
  final Future<Result<PersonalLearningPlan?>> Function({
    required SyllabusGoal newGoal,
  }) onAddSubject;

  /// The plan the student sees while the proposal is made (empty: none).
  final Future<Result<String?>> Function() loadActivePlanId;

  AddSubjectToPlanTool({
    required super.proposals,
    required this.onAddSubject,
    required this.loadActivePlanId,
  });

  @override
  String get name => 'add_subject_to_plan';

  @override
  String get description =>
      'Add a new subject to the student\'s existing learning plan, merging it '
      'with currently-planned subjects while preserving mastered topics and '
      'prior plan fragments. The plan must already exist (use create_plan '
      'first if no plan has been made). Use this when the student says they '
      'want to study a new subject, e.g. "I want to study Biology instead '
      'of Physics". Do NOT call it for mere mentions of a subject, questions '
      'about the plan, negations, or hypotheticals. '
      '${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'subjectId': {
            'type': 'string',
            'description':
                'The subjectId of the syllabus to add (e.g. "biology"). Must '
                'match a SyllabusGoal subjectId resolvable by '
                'get_syllabus_structure, or a new subject id.',
          },
          'subjectTitle': {
            'type': 'string',
            'description':
                'Human-readable title of the subject (e.g. "Biology"). '
                'Optional but recommended for confirmation messages.',
          },
          'targetDays': {
            'type': 'integer',
            'description':
                'Number of days the new subject should run, 1-365 '
                '(e.g. 90). Defaults to 30 when omitted.',
            'default': 30,
            'minimum': 1,
            'maximum': 365,
          },
          'targetHoursPerDay': {
            'type': 'integer',
            'description':
                'Study hours per day for the new subject, 1-24. '
                'Defaults to 1 when omitted.',
            'default': 1,
            'minimum': 1,
            'maximum': 24,
          },
          'syllabusCode': {
            'type': 'string',
            'description':
                'Optional syllabus code or exam-board identifier '
                '(e.g. "IB-0610").',
          },
        },
        'required': ['subjectId'],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final subjectId = AgentTool.subjectIdArg(args);

    if (subjectId.isEmpty) {
      _logger.w('add_subject_to_plan received empty subjectId');
      return {
        'success': false,
        'error': 'subjectId is required and must not be empty',
      };
    }

    final subjectTitle = args['subjectTitle']?.toString();
    final targetDays = AgentTool.intArg(args, 'targetDays') ?? 30;
    final targetHoursPerDay = AgentTool.intArg(args, 'targetHoursPerDay') ?? 1;
    final syllabusCode = args['syllabusCode']?.toString();

    // The planner clamps planDurationDays to 1-365 and takes
    // targetHoursPerDay straight into targetMinutesPerDay, so reject anything
    // outside those ranges here: the confirmation proposal must equal what is
    // actually applied (#2509).
    if (targetDays < 1 || targetDays > 365) {
      _logger.w('add_subject_to_plan received out-of-range targetDays: $targetDays');
      return {
        'success': false,
        'error': 'targetDays must be between 1 and 365 days when provided',
        'subjectId': subjectId,
      };
    }
    if (targetHoursPerDay < 1 || targetHoursPerDay > 24) {
      _logger.w(
        'add_subject_to_plan received out-of-range targetHoursPerDay: $targetHoursPerDay',
      );
      return {
        'success': false,
        'error':
            'targetHoursPerDay must be between 1 and 24 hours when provided',
        'subjectId': subjectId,
      };
    }

    final activePlan = await loadActivePlanId();
    if (activePlan.isFailure) {
      return AgentTool.errorPayload(
        tool: name,
        context: 'reading the active plan',
        error: activePlan.error,
      );
    }

    // Exactly what is applied on acceptance: normalized subjectId, parsed
    // integers, and defaults made explicit.
    final proposalArgs = <String, dynamic>{
      'subjectId': subjectId,
      'subjectTitle': subjectTitle ?? subjectId,
      'targetDays': targetDays,
      'targetHoursPerDay': targetHoursPerDay,
      if (syllabusCode != null && syllabusCode.isNotEmpty)
        'syllabusCode': syllabusCode,
    };

    return propose(
      proposalArgs,
      title: proposalArgs['subjectTitle'] as String,
      boundTo: {'expectedActivePlanId': activePlan.data?.trim() ?? ''},
    );
  }

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    final subjectId = args['subjectId'] as String;
    final title = args['subjectTitle'] as String;
    final newGoal = SyllabusGoal(
      subjectId: subjectId,
      subjectTitle: title,
      syllabusCode: args['syllabusCode'] as String? ?? '',
      targetDays: args['targetDays'] as int,
      targetHoursPerDay: args['targetHoursPerDay'] as int,
    );

    final result = await onAddSubject(newGoal: newGoal);

    if (result.isFailure) {
      _logger.w('add_subject_to_plan failed: ${result.error}');
      return {
        'success': false,
        'error':
            result.error ?? 'Unknown error adding subject to plan',
        'subjectId': subjectId,
      };
    }

    final plan = result.data;
    if (plan == null || plan.planId.trim().isEmpty) {
      _logger.w(
        'add_subject_to_plan returned success with no plan; nothing was saved',
      );
      return {
        'success': false,
        'error': 'Plan could not be generated; nothing was saved',
        'subjectId': subjectId,
      };
    }
    return {
      'success': true,
      'subjectId': subjectId,
      'subjectTitle': title,
      'planId': plan.planId,
      'totalDays': plan.dailyPlans.length,
      'message': 'I\'ll add "$title" to your existing plan, preserving your '
          'prior schedule and mastered topics.',
    };
  }
}
