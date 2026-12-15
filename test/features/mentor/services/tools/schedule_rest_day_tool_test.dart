import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/mentor/services/tools/schedule_rest_day_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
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

void main() {
  group('ScheduleRestDayTool', () {
    late FakePlannerService planner;

    setUpAll(() async {
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() => planner = FakePlannerService());

    test('first call only proposes a rest day and never mutates the plan',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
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
      );

      final date = DateTime(2026, 2, 14);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;
      expect(tool.confirmProposal(token), isTrue);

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

    test('a model-echoed token without UI confirmation changes nothing',
        () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
      );

      final date = DateTime(2026, 2, 15);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;

      // Same-turn self-confirmation: the model echoes the token back without
      // any student tap in the UI. Nothing may be applied.
      final echoed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': token,
      });

      expect(echoed['success'], isFalse);
      expect(echoed['requiresConfirmation'], isTrue);
      expect(planner.markRestDayCallCount, 0);

      // The refused proposal survives, so a later real UI confirmation plus
      // retry still applies exactly once.
      expect(tool.confirmProposal(token), isTrue);
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': token,
      });
      expect(confirmed['success'], isTrue);
      expect(planner.markRestDayCallCount, 1);
    });

    test('confirmProposal returns false for an unknown token', () async {
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
      );

      expect(tool.confirmProposal('not-a-real-token'), isFalse);
    });

    test('unknown token never marks the rest day', () async {
      planner.markRestDayResult = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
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
      );

      final proposal = await tool.execute({
        'date': DateTime(2026, 4, 1).toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;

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
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: ConfirmationGate(clock: clock),
      );

      final date = DateTime(2026, 5, 5);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;
      expect(tool.confirmProposal(token), isTrue);

      // Move past the gate's 15-minute TTL before the confirmation call.
      clock.advance(const Duration(minutes: 16));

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
      );

      final proposal = await tool.execute({
        'date': '2026-07-04T23:30:00Z',
      });
      final token = proposal['confirmationToken'] as String;
      expect(tool.confirmProposal(token), isTrue);

      final confirmed = await tool.execute({
        'date': '2026-07-04',
        'confirmationToken': token,
      });

      expect(confirmed['success'], isTrue);
      expect(planner.markRestDayCallCount, 1);
    });

    test('reports failure when markRestDay returns a failure (#810)', () async {
      // A failed savePlan must surface as a tool failure, never as an
      // applied rest day.
      planner.markRestDayFailure = true;
      final tool = ScheduleRestDayTool(
        plannerService: planner,
        localeName: 'en',
      );

      final date = DateTime(2026, 6, 20);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      expect(
          tool.confirmProposal(proposal['confirmationToken'] as String), isTrue);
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
      );

      final date = DateTime(2026, 6, 15);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      expect(
          tool.confirmProposal(proposal['confirmationToken'] as String), isTrue);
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
      );

      await tool.execute({});

      expect(planner.markRestDayCallCount, 0);
      expect(planner.lastMarkRestDayDate, isNull);
    });
  });
}
