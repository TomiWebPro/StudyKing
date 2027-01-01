import 'dart:convert';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Returns the student's local calendar day for [date].
///
/// `DateTime.parse('2026-07-05T02:00:00Z')` is a UTC instant whose
/// year/month/day fields are UTC components; reducing those with
/// `dateOnly` would name the wrong local day (e.g. Jul 4 21:00 at UTC-5).
/// Normalizing with `toLocal()` first keeps the proposal, the
/// `markRestDay` argument and the user-facing message all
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
/// an alteration of the student's commitments. The tool therefore only proposes
/// the rest day, together with the lessons it would cancel; see
/// [StudentConfirmedTool].
class ScheduleRestDayTool extends StudentConfirmedTool {
  static final Logger _logger = const Logger('ScheduleRestDayTool');
  final PlannerService _plannerService;
  final String _localeName;

  ScheduleRestDayTool({
    required super.proposals,
    required PlannerService plannerService,
    required String localeName,
  })  : _plannerService = plannerService,
        _localeName = localeName;

  @override
  String get name => 'schedule_rest_day';

  @override
  String get description =>
      'Propose a rest day for a specific date to reduce workload and protect '
      'the student from overwork. Call this only when the student explicitly '
      'asks for a rest day or a lighter day. Do NOT call it for mere mentions '
      'of rest, questions about rest days, negations, or hypotheticals. '
      'Past dates are refused. ${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'date': {
            'type': 'string',
            'description': 'ISO 8601 date or datetime to mark as a rest day '
                '(e.g. 2025-01-31T14:00:00Z)',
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

    // Propose the student's local calendar day rather than the raw instant:
    // `markRestDay` itself operates on a day-only date, so any ISO spelling
    // of the same local day is the same proposal. A UTC instant near midnight
    // (`...Z`) must first be converted to local time, or its UTC fields name
    // the wrong local day.
    final restDay = localCalendarDay(date);
    final today = localCalendarDay(_plannerService.now);
    if (restDay.isBefore(today)) {
      // An elapsed day is history (#2290): a rest day there would only hide
      // that it was missed.
      _logger.w('schedule_rest_day refused the past day $restDay');
      return {
        'success': false,
        'error': 'The date ${restDay.toIso8601String()} is in the past. A rest '
            'day can only be set for today (${today.toIso8601String()}) or '
            'later. Nothing was proposed.',
      };
    }

    // Booked lessons are part of the proposal: marking the day a rest day
    // cancels them, so the student must see exactly which commitments they
    // are confirming.
    final bookedResult = await _plannerService.bookedLessonsOn(restDay);
    if (bookedResult.isFailure || bookedResult.data == null) {
      // An unreadable schedule is not an empty day: never propose or apply a
      // rest day whose booked lessons could not be checked.
      return {
        'success': false,
        'message': l10n.toolScheduleRestDayLessonsUnreadable,
      };
    }
    final booked = bookedResult.data!;

    final activePlan = await _plannerService.getActivePlanId();
    if (activePlan.isFailure) {
      _logger.w(
        'schedule_rest_day could not read the active plan: ${activePlan.error}',
      );
      return {'success': false, 'message': l10n.toolScheduleRestDayFail};
    }

    final proposal = <String, dynamic>{
      'date': restDay.toIso8601String(),
      if (booked.isNotEmpty) 'lessons': _describe(booked),
    };
    return propose(
      proposal,
      title: '',
      boundTo: {'expectedActivePlanId': activePlan.data?.trim() ?? ''},
      note: booked.isEmpty
          ? ''
          : 'The day also has ${booked.length} booked lesson(s): '
              '${booked.map((l) => '${l.id} at ${l.startTime.toLocal()}').join(', ')}. '
              'Marking it a rest day will CANCEL them and their reminders - '
              'tell the student this explicitly.',
    );
  }

  /// The lessons as the student is shown them.
  static List<Map<String, dynamic>> _describe(List<Session> lessons) => [
        for (final lesson in lessons)
          {
            'id': lesson.id,
            // Restored sessions can be UTC; the student is shown local time.
            'startTime': lesson.startTime.toLocal().toIso8601String(),
          },
      ];

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final restDay = DateTime.parse(args['date'] as String);
    final bookedResult = await _plannerService.bookedLessonsOn(restDay);
    if (bookedResult.isFailure || bookedResult.data == null) {
      return {
        'success': false,
        'error': bookedResult.error,
        'message': l10n.toolScheduleRestDayLessonsUnreadable,
      };
    }
    final booked = bookedResult.data!;
    // A lesson added, removed or moved since the proposal is not what the
    // student agreed to cancel.
    if (jsonEncode(_describe(booked)) !=
        jsonEncode(args['lessons'] ?? const [])) {
      return {
        'success': false,
        'error': 'the booked lessons of that day changed since the proposal',
        'message': l10n.toolScheduleRestDayFail,
      };
    }
    final lessonIds = [for (final lesson in booked) lesson.id];

    // The service reads the day again and cancels only this set.
    final result = await _plannerService.markRestDay(
      restDay,
      l10n: l10n,
      confirmedLessonIds: lessonIds.isEmpty ? null : lessonIds,
    );
    final applied = result.isSuccess && result.data == true;
    return {
      'success': applied,
      'date': restDay.toIso8601String(),
      if (!applied) 'error': result.error ?? 'the day is not part of the plan',
      'message': applied
          ? (lessonIds.isEmpty
              ? l10n.toolScheduleRestDayResult(formatDate(restDay, l10n: l10n))
              : l10n.toolScheduleRestDayResultWithLessons(
                  formatDate(restDay, l10n: l10n),
                  lessonIds.length,
                ))
          : l10n.toolScheduleRestDayFail,
    };
  }
}
