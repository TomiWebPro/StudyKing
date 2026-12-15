import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';

/// Agent tool that sets the student's active syllabus focus so that
/// subsequent mentor tool calls (scheduling, question selection, lesson
/// generation) can default to the focused syllabus.
///
/// Vision Next-Term §3.1 (`scenario_multisubject_juggling` Step 3):
/// > "Student says 'Switch my focus to Math for the next 2 weeks' — the
/// > mentor should adjust the plan's pacing for Math."
///
/// Changing the focus rewrites the student's study defaults, so — per
/// `agent_must_read.md` §Mentor (no silent commitment changes) — the first
/// call only proposes and nothing is stored; the student taps Confirm in
/// the app UI (see [confirmProposal]) and only a second call with the same
/// arguments plus the confirmed token persists the change. A token echoed
/// back by the model in the same agent turn changes nothing.
///
/// The tool validates the LLM-supplied arguments and delegates the focus
/// change to [onFocusChanged], a callback that, in production, writes to
/// [SyllabusFocusService]; in tests this callback is a recording stub.
///
/// The returned map is LLM-facing (invariant English per AGENTS.md i18n
/// convention — prompts/tutor notes may stay invariant).
class SwitchSyllabusFocusTool extends AgentTool {
  static final Logger _logger = const Logger('SwitchSyllabusFocusTool');

  /// Callback that persists the new focus. In production this is wired
  /// (via the provider) to [SyllabusFocusService.setFocus]; in tests it is
  /// a recording stub. Returns [Result.success] when the focus was stored.
  final Future<Result<void>> Function({
    required String subjectId,
    String? subjectTitle,
    int? days,
  }) onFocusChanged;

  final ConfirmationGate _gate;

  SwitchSyllabusFocusTool({
    required this.onFocusChanged,
    ConfirmationGate? confirmationGate,
  }) : _gate = confirmationGate ?? ConfirmationGate();

  @override
  String get name => 'switch_syllabus_focus';

  @override
  String get description =>
      'Propose setting the active syllabus focus so that subsequent mentor tool calls '
      '(scheduling, question selection, lesson generation) default to this '
      'subject. Use this when the student says things like: focus on Math '
      'for the next 2 weeks, or switch to Chemistry. '
      'IMPORTANT: the first call only creates a proposal and returns '
      'requiresConfirmation=true plus a confirmationToken; it does NOT change '
      'anything. Present the proposed focus to the student and ask them to '
      'explicitly confirm in the app UI. A token you echo back yourself never '
      'changes anything: the student must tap Confirm first, and only then '
      'may this tool be called again with the SAME arguments plus the '
      'returned confirmationToken. Never claim the focus was changed before '
      'the confirmation call succeeds.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'subjectId': {
            'type': 'string',
            'description':
                'The subjectId of the syllabus to focus on (e.g. "math-hl"). '
                'Must match a SyllabusGoal subjectId from get_syllabus_structure.',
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
          'confirmationToken': {
            'type': 'string',
            'description':
                'The confirmationToken returned by the first (proposal) call. '
                'It becomes usable only after the student taps Confirm in the '
                'app UI. Never pass a token the student has not confirmed; '
                'omit it to create a proposal.',
          },
        },
        'required': ['subjectId'],
      };

  /// Records an explicit student confirmation performed OUTSIDE the agent
  /// loop (a UI tap on the proposal card). Returns `true` when [token] names
  /// a live pending proposal. Model tool calls must never invoke this; only
  /// the presentation layer calls it in response to a real user gesture.
  bool confirmProposal(String token) => _gate.confirm(token.trim());

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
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

    final proposal = <String, dynamic>{
      'subjectId': subjectId,
      if (subjectTitle != null) 'subjectTitle': subjectTitle,
      if (effectiveDays != null) 'days': effectiveDays,
    };

    final token = args['confirmationToken']?.toString().trim() ?? '';
    if (token.isEmpty) {
      final newToken = _gate.propose(proposal);
      return {
        'success': false,
        'requiresConfirmation': true,
        'confirmationToken': newToken,
        'proposal': proposal,
        // LLM-facing invariant English per AGENTS.md; the model paraphrases
        // this for the student.
        'message':
            'No syllabus focus has been changed. Present this proposal to the '
            'student (focus on "${subjectTitle ?? subjectId}") and ask them '
            'to explicitly confirm in the app UI. A token you echo back '
            'yourself never changes anything; only after the student taps '
            'Confirm may you call switch_syllabus_focus again with the same '
            'arguments plus confirmationToken "$newToken".',
      };
    }

    if (!_gate.consume(token, proposal)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, does '
            'not match these arguments, or was never confirmed by the student '
            'in the app UI. Nothing was changed. Present the proposal again '
            '(call switch_syllabus_focus without a token) and ask the student '
            'to confirm in the app UI.',
      };
    }

    final result = await onFocusChanged(
      subjectId: subjectId,
      subjectTitle: subjectTitle,
      days: effectiveDays,
    );

    if (result.isFailure) {
      _logger.w('switch_syllabus_focus failed: ${result.error}');
      return {
        'success': false,
        'error': result.error ?? 'Unknown error setting syllabus focus',
        'subjectId': subjectId,
      };
    }

    final durationNote =
        effectiveDays != null ? ' for $effectiveDays days' : '';
    return {
      'success': true,
      'subjectId': subjectId,
      if (subjectTitle != null) 'subjectTitle': subjectTitle,
      if (effectiveDays != null) 'days': effectiveDays,
      'message': subjectTitle != null
          ? 'Active syllabus focus set to "$subjectTitle"$durationNote.'
          : 'Active syllabus focus set to "$subjectId"$durationNote.',
    };
  }
}
