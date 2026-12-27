import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/mentor/services/tools/schedule_rest_day_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import 'test_helpers.dart';

class _AdvancingClock implements Clock {
  DateTime _now;

  _AdvancingClock(this._now);

  void advance(Duration duration) {
    _now = _now.add(duration);
  }

  @override
  DateTime now() => _now;
}

/// The gate every tool under test uses; [main]'s setUp starts a fresh one per
/// test and each confirmation below models the student's reply (#3708).
late ConfirmationGate gate;

void main() {
  group('ScheduleRestDayTool', () {
    late FakePlannerService planner;

    setUpAll(() async {
      // DateFormat needs locale date symbols outside a MaterialApp.
      await initializeDateFormatting('en');
      await initializeDateFormatting('es');
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() {
      planner = FakePlannerService();
      gate = ConfirmationGate();
    });

    test('first call only proposes a rest day and never mutates the plan',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 1, 31);
      final result = await tool.execute({
        'date': date.toIso8601String(),
      });

      // Vision §Mentor: a schedule change must not commit before the student
      // explicitly confirms. The first call is a proposal with a one-time token.
      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result['confirmationToken'], isA<String>());
      expect(result['proposal'], isA<Map<String, dynamic>>());
      expect(
        (result['proposal'] as Map<String, dynamic>)['date'],
        date.toIso8601String(),
      );
      expect(planner.markRestDayCallCount, 0);
      expect(planner.lastMarkRestDayDate, isNull);
    });

    test('confirmation token marks the rest day exactly once (single-use)',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 2, 14);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': token,
      });

      expect(confirmed['success'], isTrue);
      expect(confirmed['date'], date.toIso8601String());
      expect(planner.markRestDayCallCount, 1);
      expect(planner.lastMarkRestDayDate, date);

      // Replaying the consumed token must not mutate the plan again.
      final replay = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': token,
      });

      expect(replay['success'], isFalse);
      expect(replay['requiresConfirmation'], isTrue);
      expect(planner.markRestDayCallCount, 1);
    });

    test('unknown token never marks the rest day', () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await tool.execute({
        'date': DateTime(2026, 3, 3).toIso8601String(),
        'confirmationToken': 'not-a-real-token',
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(planner.markRestDayCallCount, 0);
    });

    test('a proposal for a different date cannot be confirmed with an old token',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final proposal = await tool.execute({
        'date': DateTime(2026, 4, 1).toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;

      gate.beginStudentTurn();
      final edited = await tool.execute({
        'date': DateTime(2026, 4, 2).toIso8601String(),
        'confirmationToken': token,
      });

      expect(edited['success'], isFalse);
      expect(edited['requiresConfirmation'], isTrue);
      expect(planner.markRestDayCallCount, 0);
    });

    test('an expired proposal cannot be confirmed', () async {
      planner.markRestDayResult = true;
      final clock = _AdvancingClock(DateTime(2026, 5, 5, 9));
      gate = ConfirmationGate(clock: clock);
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 5, 5);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;

      // Move past the gate's 15-minute TTL before the confirmation call.
      clock.advance(const Duration(minutes: 16));

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': token,
      });

      expect(confirmed['success'], isFalse);
      expect(planner.markRestDayCallCount, 0);
    });

    test('equivalent ISO spellings of the same calendar day confirm the proposal',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      // The local calendar day of this UTC instant depends on the test
      // machine's timezone, so derive the expected day in local time
      // rather than assuming the UTC date fields.
      final parsed = DateTime.parse('2026-07-04T23:30:00Z');
      final local = parsed.toLocal();
      final expectedDay = DateTime(local.year, local.month, local.day);

      final proposal = await tool.execute({
        'date': '2026-07-04T23:30:00Z',
      });
      final token = proposal['confirmationToken'] as String;
      expect(
        (proposal['proposal'] as Map<String, dynamic>)['date'],
        expectedDay.toIso8601String(),
      );

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': expectedDay.toIso8601String(),
        'confirmationToken': token,
      });

      expect(confirmed['success'], isTrue);
      expect(planner.markRestDayCallCount, 1);
      expect(planner.lastMarkRestDayDate, expectedDay);
    });

    test('a UTC instant near midnight proposes and marks the local rest day',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      // 23:30Z is already the next day in UTC+ timezones (and 02:00Z on
      // Jul 5 is still Jul 4 at UTC-5): the marked day must be the local
      // one, not the day named by the UTC fields.
      const raw = '2026-07-04T23:30:00Z';
      final local = DateTime.parse(raw).toLocal();
      final expectedDay = DateTime(local.year, local.month, local.day);

      final proposal = await tool.execute({'date': raw});
      final token = proposal['confirmationToken'] as String;
      expect(
        (proposal['proposal'] as Map<String, dynamic>)['date'],
        expectedDay.toIso8601String(),
        reason: 'proposal must name the local calendar day',
      );
      expect(planner.markRestDayCallCount, 0);

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': raw,
        'confirmationToken': token,
      });

      expect(confirmed['success'], isTrue);
      expect(planner.markRestDayCallCount, 1);
      // The confirmation token is bound to the same local day that is
      // marked and reported back to the student.
      expect(planner.lastMarkRestDayDate, expectedDay);
      expect(confirmed['date'], expectedDay.toIso8601String());
      final message = confirmed['message'] as String;
      expect(
        message,
        contains(formatDate(expectedDay, l10n: AppLocalizationsEn())),
      );
      expect(message, isNot(contains(expectedDay.toIso8601String())));
    });

    test('reports the rest day with a localized date in the Spanish locale',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'es',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 2, 3);
      final proposal = await tool.execute({'date': date.toIso8601String()});
      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isTrue);
      expect(
        confirmed['message'],
        AppLocalizationsEs().toolScheduleRestDayResult(
          formatDate(date, l10n: AppLocalizationsEs()),
        ),
      );
      expect(confirmed['message'] as String, isNot(contains('2026-')));
    });

    test('localCalendarDay converts a UTC instant to the local day', () {
      for (final raw in ['2026-07-05T02:00:00Z', '2026-07-04T23:30:00Z']) {
        final local = DateTime.parse(raw).toLocal();
        expect(
          localCalendarDay(DateTime.parse(raw)),
          DateTime(local.year, local.month, local.day),
          reason: '$raw must reduce to its local calendar day',
        );
      }
    });

    test('reports failure when markRestDay returns a failure (#810)', () async {
      // A failed savePlan must surface as a tool failure, never as an
      // applied rest day.
      planner.markRestDayFailure = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 6, 20);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isFalse);
      expect(confirmed['message'], isA<String>());
      expect(planner.markRestDayCallCount, 1);
    });

    test('reports failure when the date has no matching daily plan', () async {
      planner.markRestDayResult = true;
      planner.markRestDayNoMatch = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 6, 15);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isFalse);
      expect(confirmed['message'], isA<String>());
      expect(planner.markRestDayCallCount, 1);
    });

    test('returns validation failure for an unparseable date', () async {
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await tool.execute({
        'date': 'not-a-date',
      });

      expect(result['success'], isFalse);
      expect(
        result['message'],
        lookupAppLocalizations(const Locale('en'))
            .toolScheduleRestDayInvalidDate,
      );
      expect(planner.markRestDayCallCount, 0);
    });

    test('returns validation failure when date is missing', () async {
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(planner.markRestDayCallCount, 0);
    });

    test('does not alter the plan when date is missing', () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      await tool.execute({});

      expect(planner.markRestDayCallCount, 0);
      expect(planner.lastMarkRestDayDate, isNull);
    });

    // #4080: booked lessons are part of the rest-day proposal. The token
    // must bind them so a changed day can never be confirmed with an old
    // token, and a confirmed set is what markRestDay cancels.
    Session booked({
      String id = 'lesson-1',
      DateTime? start,
    }) =>
        Session(
          id: id,
          studentId: 'test-student',
          startTime: start ?? DateTime(2026, 8, 4, 9),
          type: SessionType.tutoring,
          status: SessionStatus.planned,
          reminderScheduled: true,
        );

    test('a day with booked lessons proposes their cancellation and '
        'mutates nothing', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 8, 4);
      final proposal = await tool.execute({'date': date.toIso8601String()});

      expect(proposal['success'], isFalse);
      expect(proposal['requiresConfirmation'], isTrue);
      final shown = proposal['proposal'] as Map<String, dynamic>;
      expect(shown['date'], date.toIso8601String());
      expect(shown['lessons'], [
        {
          'id': 'lesson-1',
          'startTime': DateTime(2026, 8, 4, 9).toIso8601String(),
        },
      ]);
      expect(planner.markRestDayCallCount, 0);
    });

    test('a day without booked lessons keeps the date-only proposal',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final proposal = await tool.execute({
        'date': DateTime(2026, 8, 5).toIso8601String(),
      });

      final shown = proposal['proposal'] as Map<String, dynamic>;
      expect(shown.containsKey('lessons'), isFalse);
    });

    test('confirming a lesson proposal cancels exactly the listed lessons',
        () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 8, 4);
      final proposal = await tool.execute({'date': date.toIso8601String()});
      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isTrue);
      expect(planner.markRestDayCallCount, 1);
      expect(planner.lastConfirmedLessonIds, ['lesson-1']);
    });

    test('a lesson added between proposal and confirmation invalidates '
        'the token', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 8, 4);
      final proposal = await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessons = [
        booked(),
        booked(id: 'lesson-2', start: DateTime(2026, 8, 4, 14)),
      ];

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isFalse);
      expect(planner.markRestDayCallCount, 0);
    });

    test('a lesson removed between proposal and confirmation invalidates '
        'the token', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [
        booked(),
        booked(id: 'lesson-2', start: DateTime(2026, 8, 4, 14)),
      ];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 8, 4);
      final proposal = await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessons = [booked()];

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isFalse);
      expect(planner.markRestDayCallCount, 0);
    });

    test('a lesson moved between proposal and confirmation invalidates '
        'the token', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 8, 4);
      final proposal = await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessons = [booked(start: DateTime(2026, 8, 4, 10))];

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isFalse);
      expect(planner.markRestDayCallCount, 0);
    });

    test('unreadable booked lessons at confirmation time never mark '
        'the rest day', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 8, 4);
      final proposal = await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessonsFailure = true;

      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isFalse);
      expect(
        confirmed['message'],
        AppLocalizationsEn().toolScheduleRestDayLessonsUnreadable,
      );
      expect(planner.markRestDayCallCount, 0);
    });

    test('unreadable booked lessons never propose or mark a rest day',
        () async {
      planner.bookedLessonsFailure = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await tool.execute({
        'date': DateTime(2026, 8, 4).toIso8601String(),
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull);
      expect(
        result['message'],
        AppLocalizationsEn().toolScheduleRestDayLessonsUnreadable,
      );
      expect(planner.markRestDayCallCount, 0);
    });

    test('reports cancelled lessons in the Spanish locale', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'es',
        confirmationGate: gate,
      );

      final date = DateTime(2026, 8, 4);
      final proposal = await tool.execute({'date': date.toIso8601String()});
      gate.beginStudentTurn();
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isTrue);
      expect(
        confirmed['message'],
        AppLocalizationsEs().toolScheduleRestDayResultWithLessons(
          formatDate(date, l10n: AppLocalizationsEs()),
          1,
        ),
      );
    });
  });
}
