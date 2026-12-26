import 'package:flutter/material.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Returns the student's local calendar day for [date].
///
/// `DateTime.parse('2026-07-05T02:00:00Z')` is a UTC instant whose
/// year/month/day fields are UTC components; reducing those with
/// `dateOnly` would name the wrong local day (e.g. Jul 4 21:00 at UTC-5).
/// Normalizing with `toLocal()` first keeps the proposal, the confirmation
/// fingerprint, the `markRestDay` argument and the user-facing message all
/// bound to the same local day. Delegates to the app-wide
/// [DateTimeX.localCalendarDay] so every day boundary shares one definition.
DateTime localCalendarDay(DateTime date) => date.localCalendarDay;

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
      'the student from overwork. Call this only when the student explicitly '
      'asks for a rest day or a lighter day. Do NOT call it for mere mentions '
      'of rest, questions about rest days, negations, or hypotheticals. '
      'IMPORTANT: the first call only creates a '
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

    // Bind the confirmation token to the student's local calendar day
    // rather than the raw instant: `markRestDay` itself operates on a
    // day-only date, so any ISO spelling of the same local day must confirm
    // the same proposal. A UTC instant near midnight (`...Z`) must first be
    // converted to local time, or its UTC fields name the wrong local day.
    final restDay = localCalendarDay(date);

    // Booked lessons are part of the proposal: marking the day a rest day
    // cancels them, so the student must see exactly which commitments they
    // are confirming. Re-read on every call: a lesson added, removed or moved
    // between proposal and confirmation changes the fingerprint and the old
    // token can no longer confirm it.
    final bookedResult = await _plannerService.bookedLessonsOn(restDay);
    if (bookedResult.isFailure) {
      // An unreadable schedule is not an empty day: never propose or apply a
      // rest day whose booked lessons could not be checked.
      return {
        'success': false,
        'message': l10n.toolScheduleRestDayLessonsUnreadable,
      };
    }
    final booked = bookedResult.data ?? const <Session>[];

    final proposal = <String, dynamic>{
      'date': restDay.toIso8601String(),
      if (booked.isNotEmpty)
        'lessons': [
          for (final lesson in booked)
            {
              'id': lesson.id,
              // Restored sessions can be UTC; the student and the token are
              // bound to the local time they were shown.
              'startTime': lesson.startTime.toLocal().toIso8601String(),
            },
        ],
    };
    final token = args['confirmationToken']?.toString().trim() ?? '';

    if (token.isEmpty) {
      final newToken = _gate.propose(proposal);
      final lessonNote = booked.isEmpty
          ? ''
          : ' The day also has ${booked.length} booked lesson(s): '
              '${booked.map((l) => '${l.id} at ${l.startTime.toLocal()}').join(', ')}. '
              'Marking it a rest day will CANCEL them and their reminders - '
              'tell the student this explicitly.';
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
            'explicitly confirm.$lessonNote Only after they agree, call '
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
            'Student confirmation is required and the token could not be '
            'used: it is unknown, expired, already used, does not match this '
            'date and booked lessons, or it was minted in this same turn. Nothing was changed. '
            'Present the proposal to the student and wait for their reply '
            'confirming it before calling schedule_rest_day again.',
      };
    }

    // The confirmed set is exactly what the token was proposed for; the
    // service re-reads the day and cancels only an unchanged set.
    final result = await _plannerService.markRestDay(
      restDay,
      l10n: l10n,
      confirmedLessonIds:
          booked.isEmpty ? null : [for (final lesson in booked) lesson.id],
    );
    final applied = result.isSuccess && result.data == true;
    return {
      'success': applied,
      'date': restDay.toIso8601String(),
      'message': applied
          ? (booked.isEmpty
              ? l10n.toolScheduleRestDayResult(formatDate(restDay, l10n: l10n))
              : l10n.toolScheduleRestDayResultWithLessons(
                  formatDate(restDay, l10n: l10n),
                  booked.length,
                ))
          : l10n.toolScheduleRestDayFail,
    };
  }
}
