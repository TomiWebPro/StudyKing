import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/mentor/services/tools/schedule_rest_day_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import 'test_helpers.dart';

void main() {
  group('ScheduleRestDayTool', () {
    late FakePlannerService planner;
    late FakePendingActionRepository pendingActions;

    setUpAll(() async {
      // DateFormat needs locale date symbols outside a MaterialApp.
      await initializeDateFormatting('en');
      await initializeDateFormatting('es');
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() {
      // The dates below lie in 2026; past days are refused (#2290).
      planner = FakePlannerService()..clockNow = DateTime(2026, 1, 20, 9);
      pendingActions = FakePendingActionRepository();
    });

    test('first call only proposes a rest day and never mutates the plan',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 1, 31);
      final result = await tool.execute({
        'date': date.toIso8601String(),
      });

      // Vision §Mentor: a schedule change must not commit before the student
      // explicitly confirms. The call only files a proposal.
      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result.containsKey('confirmationToken'), isFalse);
      expect(pendingActions.actions.keys, [result['pendingActionId']]);
      expect(result['proposal'], isA<Map<String, dynamic>>());
      expect(
        (result['proposal'] as Map<String, dynamic>)['date'],
        date.toIso8601String(),
      );
      expect(planner.markRestDayCallCount, 0);
      expect(planner.lastMarkRestDayDate, isNull);
    });

    test('accepting the proposal marks the rest day', () async {
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 2, 14);
      final accepted = await proposeAndAccept(tool, {
        'date': date.toIso8601String(),
      });

      expect(accepted['success'], isTrue);
      expect(accepted['date'], date.toIso8601String());
      expect(planner.markRestDayCallCount, 1);
      expect(planner.lastMarkRestDayDate, date);
    });

    test('repeating the call with an invented token marks nothing (#166)',
        () async {
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      final proposal = await tool.execute({'date': '2026-04-01'});
      final repeated = await tool.execute({
        'date': '2026-04-01',
        'confirmationToken': proposal['pendingActionId'],
      });
      final edited = await tool.execute({
        'date': '2026-04-02',
        'confirmationToken': proposal['pendingActionId'],
      });

      expect(repeated['pendingActionId'], proposal['pendingActionId']);
      expect(edited['pendingActionId'], isNot(proposal['pendingActionId']));
      expect(planner.markRestDayCallCount, 0);
    });

    test('a proposal is bound to the active plan', () async {
      planner.activePlanId = 'plan-a';
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      await tool.execute({'date': '2026-04-01'});

      expect(
        pendingActions.actions.values.single.payload['expectedActivePlanId'],
        'plan-a',
      );
    });

    test('refuses a past day, takes today and later ones (#2290)', () async {
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      final past = await tool.execute({'date': '2026-01-19T23:59:00'});
      expect(past['success'], isFalse);
      expect(past['requiresConfirmation'], isNull);
      expect(past['error'], contains('in the past'));
      expect(pendingActions.actions, isEmpty);

      for (final day in ['2026-01-20', '2026-01-21']) {
        final result = await tool.execute({'date': day});
        expect(result['requiresConfirmation'], isTrue, reason: day);
      }
      expect(pendingActions.actions, hasLength(2));
    });

    test('equivalent ISO spellings of the same calendar day are one proposal',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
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
      final again = await tool.execute({
        'date': expectedDay.toIso8601String(),
      });
      expect(
        (proposal['proposal'] as Map<String, dynamic>)['date'],
        expectedDay.toIso8601String(),
      );
      expect(again['pendingActionId'], proposal['pendingActionId']);

      final confirmed = await proposeAndAccept(tool, {
        'date': '2026-07-04T23:30:00Z',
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
        proposals: fakeProposals(repository: pendingActions),
      );

      // 23:30Z is already the next day in UTC+ timezones (and 02:00Z on
      // Jul 5 is still Jul 4 at UTC-5): the marked day must be the local
      // one, not the day named by the UTC fields.
      const raw = '2026-07-04T23:30:00Z';
      final local = DateTime.parse(raw).toLocal();
      final expectedDay = DateTime(local.year, local.month, local.day);

      final proposal = await tool.execute({'date': raw});
      expect(
        (proposal['proposal'] as Map<String, dynamic>)['date'],
        expectedDay.toIso8601String(),
        reason: 'proposal must name the local calendar day',
      );
      expect(planner.markRestDayCallCount, 0);

      final confirmed = await proposeAndAccept(tool, {'date': raw});

      expect(confirmed['success'], isTrue);
      expect(planner.markRestDayCallCount, 1);
      // The proposal names the same local day that is marked and reported
      // back to the student.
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
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 2, 3);
      final confirmed = await proposeAndAccept(tool, {
        'date': date.toIso8601String(),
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
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 6, 20);
      final confirmed = await proposeAndAccept(tool, {
        'date': date.toIso8601String(),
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
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 6, 15);
      final confirmed = await proposeAndAccept(tool, {
        'date': date.toIso8601String(),
      });

      expect(confirmed['success'], isFalse);
      expect(confirmed['message'], isA<String>());
      expect(planner.markRestDayCallCount, 1);
    });

    test('returns validation failure for an unparseable date', () async {
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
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
        proposals: fakeProposals(repository: pendingActions),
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
        proposals: fakeProposals(repository: pendingActions),
      );

      await tool.execute({});

      expect(planner.markRestDayCallCount, 0);
      expect(planner.lastMarkRestDayDate, isNull);
    });

    // #4080: booked lessons are part of the rest-day proposal: a day that
    // changed since is refused, and the shown set is what markRestDay cancels.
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
        proposals: fakeProposals(repository: pendingActions),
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
        proposals: fakeProposals(repository: pendingActions),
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
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 8, 4);
      final confirmed = await proposeAndAccept(tool, {
        'date': date.toIso8601String(),
      });

      expect(confirmed['success'], isTrue);
      expect(planner.markRestDayCallCount, 1);
      expect(planner.lastConfirmedLessonIds, ['lesson-1']);
    });

    test('a lesson added after the proposal keeps '
        'the day as it is', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 8, 4);
      await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessons = [
        booked(),
        booked(id: 'lesson-2', start: DateTime(2026, 8, 4, 14)),
      ];

      final confirmed = await tool.applyConfirmed(
        pendingActions.actions.values.single.payload['args']
            as Map<String, dynamic>,
      );

      expect(confirmed['success'], isFalse);
      expect(planner.markRestDayCallCount, 0);
    });

    test('a lesson removed after the proposal keeps '
        'the day as it is', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [
        booked(),
        booked(id: 'lesson-2', start: DateTime(2026, 8, 4, 14)),
      ];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 8, 4);
      await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessons = [booked()];

      final confirmed = await tool.applyConfirmed(
        pendingActions.actions.values.single.payload['args']
            as Map<String, dynamic>,
      );

      expect(confirmed['success'], isFalse);
      expect(planner.markRestDayCallCount, 0);
    });

    test('a lesson moved after the proposal keeps '
        'the day as it is', () async {
      planner.markRestDayResult = true;
      planner.bookedLessons = [booked()];
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 8, 4);
      await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessons = [booked(start: DateTime(2026, 8, 4, 10))];

      final confirmed = await tool.applyConfirmed(
        pendingActions.actions.values.single.payload['args']
            as Map<String, dynamic>,
      );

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
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 8, 4);
      await tool.execute({'date': date.toIso8601String()});
      planner.bookedLessonsFailure = true;

      final confirmed = await tool.applyConfirmed(
        pendingActions.actions.values.single.payload['args']
            as Map<String, dynamic>,
      );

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
        proposals: fakeProposals(repository: pendingActions),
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
        proposals: fakeProposals(repository: pendingActions),
      );

      final date = DateTime(2026, 8, 4);
      final confirmed = await proposeAndAccept(tool, {
        'date': date.toIso8601String(),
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
