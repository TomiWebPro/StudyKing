import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that marks a study day as a rest day so the plan protects the
/// student from overwork.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// `PlannerService.markRestDay` rewrites the day's targets and focus, so it is
/// an alteration of the student's commitments. The tool therefore never mutates
/// the plan on its first invocation:
///
/// 1. First call validates the request and returns `requiresConfirmation: true`
///    plus a one-time `confirmationToken` from [ConfirmationGate]. Nothing is
///    persisted.
/// 2. The model must present the proposal and ask the student to confirm.
/// 3. The student taps Confirm in the app UI, which calls [confirmProposal].
/// 4. Only then may the tool be called again with the same date plus that
///    token; only then is [PlannerService.markRestDay] invoked.
///
/// The token is single-use, bound to the exact rest-day date, and unusable
/// until the student confirms it in the UI — a token echoed back by the model
/// in the same agent turn commits nothing.
class ScheduleRestDayTool extends AgentTool {
  static final Logger _logger = const Logger('ScheduleRestDayTool');
  final PlannerService _plannerService;
  final String _localeName;
  final ConfirmationGate _gate;

  ScheduleRestDayTool({
    required PlannerService plannerService,
    required String localeName,
    ConfirmationGate? confirmationGate,
  })  : _plannerService = plannerService,
        _localeName = localeName,
        _gate = confirmationGate ?? ConfirmationGate();

  @override
  String get name => 'schedule_rest_day';

  @override
  String get description =>
      'Propose a rest day for a specific date to reduce workload and protect '
      'the student from overwork. IMPORTANT: the first call only creates a '
      'proposal and returns requiresConfirmation=true plus a confirmationToken; '
      'it does NOT change the study plan. Present the proposed rest day to the '
      'student and ask them to explicitly confirm in the app UI. A token you '
      'echo back yourself never changes anything: the student must tap Confirm '
      'first, and only then may this tool be called again with the SAME date '
      'plus the returned confirmationToken. '
      'Never claim a rest day is scheduled before the confirmation call succeeds.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'date': {
            'type': 'string',
            'description': 'ISO 8601 date or datetime to mark as a rest day '
                '(e.g. 2025-01-31T14:00:00Z)',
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
        'required': ['date'],
      };

  /// Records an explicit student confirmation performed OUTSIDE the agent
  /// loop (a UI tap on the proposal card). Returns `true` when [token] names
  /// a live pending proposal. Model tool calls must never invoke this; only
  /// the presentation layer calls it in response to a real user gesture.
  bool confirmProposal(String token) => _gate.confirm(token.trim());

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));

    // The LLM may emit relative or non-ISO date strings (e.g. "tomorrow")
    // despite the schema. Parse defensively and report a validation failure
    // instead of letting FormatException escape execute().
    final dateRaw = args['date'];
    DateTime? date;
    if (dateRaw is String && dateRaw.isNotEmpty) {
      try {
        date = DateTime.parse(dateRaw);
      } catch (e) {
        _logger.w(
          'schedule_rest_day received unparseable date: $dateRaw',
          e,
        );
      }
    } else {
      _logger.w('schedule_rest_day called without a date string');
    }

    if (date == null) {
      return {
        'success': false,
        'message': l10n.toolScheduleRestDayInvalidDate,
      };
    }

    // Bind the confirmation token to the calendar day rather than the raw
    // instant: `markRestDay` itself operates on `date.dateOnly`, so any ISO
    // spelling of the same day must confirm the same proposal.
    final proposal = <String, dynamic>{
      'date': date.dateOnly.toIso8601String(),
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
            'No rest day has been scheduled. Present this proposal to the '
            'student ("rest day on ${proposal['date']}") and ask them to '
            'explicitly confirm in the app UI. A token you echo back yourself '
            'never changes anything; only after the student taps Confirm may '
            'you call schedule_rest_day again with the same date plus '
            'confirmationToken "$newToken". In agent mode no automatic '
            'confirmation dialog appears, so the chat message itself must ask '
            'for confirmation.',
      };
    }

    if (!_gate.consume(token, proposal)) {
      return {
        'success': false,
        'requiresConfirmation': true,
        'message':
            'The confirmation token is unknown, expired, already used, does '
            'not match this date, or was never confirmed by the student in '
            'the app UI. Nothing was changed. Present the proposal again '
            '(call schedule_rest_day without a token) and ask the student '
            'to confirm in the app UI.',
      };
    }

    final result = await _plannerService.markRestDay(date, l10n: l10n);
    final applied = result.isSuccess && result.data == true;
    return {
      'success': applied,
      'date': date.toIso8601String(),
      'message': applied
          ? l10n.toolScheduleRestDayResult(date.toIso8601String())
          : l10n.toolScheduleRestDayFail,
    };
  }
}
