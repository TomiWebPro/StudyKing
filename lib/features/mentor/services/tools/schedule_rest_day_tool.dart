import 'package:flutter/material.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/clock.dart';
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
/// 3. Only after the student explicitly agrees does the model call the tool
///    again with the same date plus that token; only then is
///    [PlannerService.markRestDay] invoked.
///
/// The token is single-use and bound to the exact rest-day date, so a stale or
/// edited proposal can never be applied with an earlier token.
class ScheduleRestDayTool extends AgentTool {
  static final Logger _logger = const Logger('ScheduleRestDayTool');
  final PlannerService _plannerService;
  final String _localeName;
  final ConfirmationGate _gate;
  final Clock _clock;

  ScheduleRestDayTool({
    required PlannerService plannerService,
    required String localeName,
    ConfirmationGate? confirmationGate,
    Clock? clock,
  })  : _plannerService = plannerService,
        _localeName = localeName,
        _gate = confirmationGate ?? ConfirmationGate(),
        _clock = clock ?? SystemClock();

  @override
  String get name => 'schedule_rest_day';

  @override
  String get description =>
      'Propose a rest day for a specific date to reduce workload and protect '
      'the student from overwork. IMPORTANT: the first call only creates a '
      'proposal and returns requiresConfirmation=true plus a confirmationToken; '
      'it does NOT change the study plan. Present the proposed rest day to the '
      'student and ask them to explicitly confirm. Only after the student '
      'agrees, call this tool again with the SAME date plus the returned '
      'confirmationToken. Never claim a rest day is scheduled before the '
      'confirmation call succeeds.';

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
                'Provide it only after the student has explicitly confirmed the '
                'exact proposal. Omit it to create a proposal.',
          },
        },
        'required': ['date'],
      };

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

    // A rest day only protects future workload: rewriting an elapsed day
    // zeroes targets that were already due and counts the day as completed.
    // Reject it before any proposal/token is issued so nothing is persisted.
    final today = _clock.now().dateOnly;
    if (date.dateOnly.isBefore(today)) {
      _logger.w(
        'schedule_rest_day refused elapsed date ${date.dateOnly} (today $today)',
      );
      return {
        'success': false,
        'message': l10n.toolScheduleRestDayPastDate,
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
            'explicitly confirm. Only after they agree, call '
            'schedule_rest_day again with the same date plus '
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
            'The confirmation token is unknown, expired, already used, or does '
            'not match this date. Nothing was changed. Present the proposal '
            'again (call schedule_rest_day without a token) and ask the student '
            'to confirm.',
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
