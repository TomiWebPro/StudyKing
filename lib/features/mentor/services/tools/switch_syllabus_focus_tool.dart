import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

/// Agent tool that sets (or clears) the student's active syllabus focus so
/// that subsequent mentor tool calls (scheduling, question selection, lesson
/// generation) can default to the focused syllabus.
///
/// Vision Next-Term §3.1 (`scenario_multisubject_juggling` Step 3):
/// > "Student says 'Switch my focus to Math for the next 2 weeks' — the
/// > mentor should adjust the plan's pacing for Math."
///
/// The tool validates the LLM-supplied arguments and files the change for the
/// student to accept (#166). Accepting it delegates the focus change to
/// [onFocusChanged] / [onClearFocus], callbacks that, in production, write to
/// [SyllabusFocusService]; in tests these callbacks are recording stubs.
///
/// `subjectId` is validated against the student's real [SyllabusGoal] ids
/// (#2506): a hallucinated id must never become the active focus, because
/// downstream tools (`review_mistakes`, scheduling) would then query a
/// subject that does not exist and silently return nothing.
///
/// The returned map is LLM-facing (invariant English per AGENTS.md i18n
/// convention — prompts/tutor notes may stay invariant).
class SwitchSyllabusFocusTool extends StudentConfirmedTool {
  static final Logger _logger = const Logger('SwitchSyllabusFocusTool');

  /// Action value: change the active focus to [subjectId].
  static const String setAction = 'set';

  /// Action value: clear the active focus, returning to implicit
  /// (upcoming-lesson / single-goal) syllabus resolution.
  static const String clearAction = 'clear';

  /// Callback that persists the new focus. In production this is wired
  /// (via the provider) to [SyllabusFocusService.setFocus]; in tests it is
  /// a recording stub. Returns [Result.success] when the focus was stored.
  final Future<Result<void>> Function({
    required String subjectId,
    String? subjectTitle,
    int? days,
  }) onFocusChanged;

  /// Callback that clears the active focus. In production this is wired
  /// (via the provider) to [SyllabusFocusService.clearFocus]; in tests it is
  /// a recording stub. Returns [Result.success] when the focus was cleared.
  final Future<Result<void>> Function() onClearFocus;

  /// Loads the student's current syllabus goals so `subjectId` can be
  /// validated against real ids instead of trusting the LLM (#2506).
  final Future<Result<List<SyllabusGoal>>> Function() loadSyllabusGoals;

  SwitchSyllabusFocusTool({
    required super.proposals,
    required this.onFocusChanged,
    required this.onClearFocus,
    required this.loadSyllabusGoals,
  });

  @override
  String get name => 'switch_syllabus_focus';

  @override
  String get description =>
      'Set or clear the active syllabus focus so that subsequent mentor tool '
      'calls (scheduling, question selection, lesson generation) default to '
      'this subject. Use action "set" when the student says things like: '
      'focus on Math for the next 2 weeks, or switch to Chemistry. Use '
      'action "clear" when the student asks to drop/clear the focus. Only '
      'call this tool when the student explicitly requests the change. '
      '${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'action': {
            'type': 'string',
            'enum': [setAction, clearAction],
            'description':
                'What to do: "set" (default) changes the active focus to '
                'subjectId; "clear" removes the active focus so the mentor '
                'returns to implicit syllabus resolution. Use "clear" only '
                'when the student explicitly asks to clear the focus.',
          },
          'subjectId': {
            'type': 'string',
            'description':
                'The subjectId of the syllabus to focus on (e.g. "math-hl"). '
                'Required when action is "set". Must match a SyllabusGoal '
                'subjectId from get_syllabus_structure; unknown ids are '
                'rejected with the list of valid ids.',
          },
          'subjectTitle': {
            'type': 'string',
            'description':
                'Human-readable title of the subject (e.g. "Math AA HL"). '
                'Optional but recommended for confirmation messages.',
          },
          'days': {
            'type': 'integer',
            'description': 'Optional focus duration in days (e.g. 14 for '
                '"next 2 weeks"). The focus expires after this many days. '
                'Maximum ${SyllabusFocusService.maxFocusDays} days; larger '
                'values are clamped. If omitted, the focus is indefinite '
                'until changed.',
            'minimum': 1,
            'maximum': SyllabusFocusService.maxFocusDays,
          },
        },
        'required': ['action'],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final actionRaw = args['action']?.toString().normalized ?? '';
    // Tolerate callers that omit `action` (older prompts): default to set.
    final action = actionRaw.isEmpty ? setAction : actionRaw;

    if (action == clearAction) {
      return propose({'action': clearAction}, title: '');
    }

    if (action != setAction) {
      _logger.w('switch_syllabus_focus received unknown action: $action');
      return {
        'success': false,
        'error': 'action must be "$setAction" or "$clearAction"',
        'validActions': [setAction, clearAction],
      };
    }

    final subjectIdRaw = args['subjectId']?.toString() ?? '';
    final subjectId = subjectIdRaw.normalized;

    if (subjectId.isEmpty) {
      _logger.w('switch_syllabus_focus received empty subjectId');
      return {
        'success': false,
        'error': 'subjectId is required and must not be empty',
      };
    }

    final subjectTitle = args['subjectTitle']?.toString();
    final days = AgentTool.intArg(args, 'days');

    if (days != null && days <= 0) {
      _logger.w('switch_syllabus_focus received non-positive days: $days');
      return {
        'success': false,
        'error': 'days must be a positive integer when provided',
        'subjectId': subjectId,
      };
    }

    // Clamp an untrusted, unbounded duration (#1048) and report/store
    // only the effective value, so the "for N days" claim matches the
    // expiry SyllabusFocusService actually records.
    final effectiveDays =
        days != null && days > SyllabusFocusService.maxFocusDays
            ? SyllabusFocusService.maxFocusDays
            : days;
    if (effectiveDays != days) {
      _logger.w(
        'switch_syllabus_focus clamped days $days to $effectiveDays',
      );
    }

    // #2506: never persist an id that is not a real SyllabusGoal. The
    // description promised this all along; without it a hallucinated id
    // silently scopes downstream tools to a nonexistent subject.
    final goalsResult = await loadSyllabusGoals();
    if (goalsResult.isFailure) {
      _logger.w(
        'switch_syllabus_focus could not load syllabus goals: '
        '${goalsResult.error}',
      );
      return {
        'success': false,
        'subjectId': subjectId,
        'error': 'Could not load the student\'s syllabus goals: '
            '${goalsResult.error ?? 'unknown error'}',
      };
    }

    final goals = goalsResult.requireData();
    final validSubjectIds = goals.map((g) => g.subjectId).toList();

    // Match with .normalized on both sides: the LLM-supplied id is
    // normalized above, but stored goal ids are not guaranteed lowercase.
    SyllabusGoal? matchingGoal;
    for (final goal in goals) {
      if (goal.subjectId.normalized == subjectId) {
        matchingGoal = goal;
        break;
      }
    }

    if (matchingGoal == null) {
      _logger.w(
        'switch_syllabus_focus rejected unknown subjectId "$subjectId"; '
        'valid subjectIds: $validSubjectIds',
      );
      return {
        'success': false,
        'code': 'unknown_subject_id',
        'subjectId': subjectId,
        'validSubjectIds': validSubjectIds,
        'error': validSubjectIds.isEmpty
            ? 'No syllabus goals are configured for this student, so no '
                'focus can be set. Create a study plan first.'
            : 'Unknown subjectId "$subjectId". Valid subjectIds: '
                '${validSubjectIds.join(', ')}',
      };
    }

    // Store the goal's canonical id so the context builder's exact match
    // resolves it.
    final canonicalSubjectId = matchingGoal.subjectId;

    return propose(
      {
        'action': setAction,
        'subjectId': canonicalSubjectId,
        if (subjectTitle != null) 'subjectTitle': subjectTitle,
        if (effectiveDays != null) 'days': effectiveDays,
      },
      title: matchingGoal.subjectTitle,
    );
  }

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    if (args['action'] == clearAction) {
      final clearResult = await onClearFocus();
      if (clearResult.isFailure) {
        _logger.w('switch_syllabus_focus clear failed: ${clearResult.error}');
        return {
          'success': false,
          'action': clearAction,
          'error': clearResult.error ?? 'Unknown error clearing syllabus focus',
        };
      }
      return {
        'success': true,
        'action': clearAction,
        'message': 'Active syllabus focus cleared.',
      };
    }

    final canonicalSubjectId = args['subjectId'] as String;
    final subjectTitle = args['subjectTitle'] as String?;
    final effectiveDays = AgentTool.intArg(args, 'days');
    final result = await onFocusChanged(
      subjectId: canonicalSubjectId,
      subjectTitle: subjectTitle,
      days: effectiveDays,
    );

    if (result.isFailure) {
      _logger.w('switch_syllabus_focus failed: ${result.error}');
      return {
        'success': false,
        'error': result.error ?? 'Unknown error setting syllabus focus',
        'subjectId': canonicalSubjectId,
      };
    }

    final durationNote =
        effectiveDays != null ? ' for $effectiveDays days' : '';
    return {
      'success': true,
      'action': setAction,
      'subjectId': canonicalSubjectId,
      if (subjectTitle != null) 'subjectTitle': subjectTitle,
      if (effectiveDays != null) 'days': effectiveDays,
      'message': subjectTitle != null
          ? 'Active syllabus focus set to "$subjectTitle"$durationNote.'
          : 'Active syllabus focus set to "$canonicalSubjectId"$durationNote.',
    };
  }
}
