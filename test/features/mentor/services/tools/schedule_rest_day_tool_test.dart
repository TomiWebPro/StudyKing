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
      final tool = _makeTool(planner);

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
      final tool = _makeTool(planner);

      final date = DateTime(2026, 2, 14);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;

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
      final tool = _makeTool(planner);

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
      final tool = _makeTool(planner);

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
      final tool = _makeTool(
        planner,
        clock: clock,
        gate: ConfirmationGate(clock: clock),
      );

      final date = DateTime(2026, 5, 5);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final token = proposal['confirmationToken'] as String;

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
      final tool = _makeTool(planner);

      final proposal = await tool.execute({
        'date': '2026-07-04T23:30:00Z',
      });
      final token = proposal['confirmationToken'] as String;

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
      final tool = _makeTool(planner);

      final date = DateTime(2026, 6, 20);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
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
      final tool = _makeTool(planner);

      final date = DateTime(2026, 6, 15);
      final proposal = await tool.execute({
        'date': date.toIso8601String(),
      });
      final confirmed = await tool.execute({
        'date': date.toIso8601String(),
        'confirmationToken': proposal['confirmationToken'] as String,
      });

      expect(confirmed['success'], isFalse);
      expect(confirmed['message'], isA<String>());
      expect(planner.markRestDayCallCount, 1);
    });

    test('returns validation failure for an unparseable date', () async {
      final tool = _makeTool(planner);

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
      final tool = _makeTool(planner);

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(planner.markRestDayCallCount, 0);
    });

    test('does not alter the plan when date is missing', () async {
      planner.markRestDayResult = true;
      final tool = _makeTool(planner);

      await tool.execute({});

      expect(planner.markRestDayCallCount, 0);
      expect(planner.lastMarkRestDayDate, isNull);
    });

    group('past dates', () {
      // Any fixed "now" works: the three cases are built relative to it.
      final now = DateTime(2026, 5, 10, 12);
      late _AdvancingClock clock;

      setUp(() => clock = _AdvancingClock(now));

      test('a past date is refused and persists nothing', () async {
        planner.markRestDayResult = true;
        final tool = _makeTool(planner, clock: clock);

        final result = await tool.execute({
          'date': DateTime(2026, 5, 9).toIso8601String(),
        });

        expect(result['success'], isFalse);
        expect(
          result['message'],
          lookupAppLocalizations(const Locale('en'))
              .toolScheduleRestDayPastDate,
        );
        // No proposal/token is issued for an elapsed date, so it can never
        // be confirmed later either.
        expect(result['requiresConfirmation'], isNull);
        expect(result['confirmationToken'], isNull);
        expect(planner.markRestDayCallCount, 0);
        expect(planner.lastMarkRestDayDate, isNull);
      });

      test('a past date is refused even with a valid token for another day',
          () async {
        planner.markRestDayResult = true;
        final tool = _makeTool(planner, clock: clock);

        final proposal = await tool.execute({
          'date': DateTime(2026, 5, 10).toIso8601String(),
        });
        final token = proposal['confirmationToken'] as String;

        final confirmed = await tool.execute({
          'date': DateTime(2026, 5, 9).toIso8601String(),
          'confirmationToken': token,
        });

        expect(confirmed['success'], isFalse);
        expect(
          confirmed['message'],
          lookupAppLocalizations(const Locale('en'))
              .toolScheduleRestDayPastDate,
        );
        expect(planner.markRestDayCallCount, 0);
      });

      test('today is accepted', () async {
        planner.markRestDayResult = true;
        final tool = _makeTool(planner, clock: clock);

        final proposal = await tool.execute({
          'date': DateTime(2026, 5, 10, 8).toIso8601String(),
        });
        expect(proposal['requiresConfirmation'], isTrue);

        final confirmed = await tool.execute({
          'date': DateTime(2026, 5, 10).toIso8601String(),
          'confirmationToken': proposal['confirmationToken'] as String,
        });

        expect(confirmed['success'], isTrue);
        expect(planner.markRestDayCallCount, 1);
      });

      test('a future date is accepted', () async {
        planner.markRestDayResult = true;
        final tool = _makeTool(planner, clock: clock);

        final proposal = await tool.execute({
          'date': DateTime(2026, 5, 11).toIso8601String(),
        });
        expect(proposal['requiresConfirmation'], isTrue);

        final confirmed = await tool.execute({
          'date': DateTime(2026, 5, 11).toIso8601String(),
          'confirmationToken': proposal['confirmationToken'] as String,
        });

        expect(confirmed['success'], isTrue);
        expect(planner.markRestDayCallCount, 1);
      });
    });
  });
}

/// Builds the tool with a pinned clock so the fixed dates used throughout
/// this suite keep their intended past/today/future relationship regardless
/// of when the suite runs.
ScheduleRestDayTool _makeTool(
  FakePlannerService planner, {
  Clock? clock,
  ConfirmationGate? gate,
}) {
  return ScheduleRestDayTool(
    plannerService: planner,
    localeName: 'en',
    confirmationGate: gate,
    clock: clock ?? _AdvancingClock(DateTime(2026, 1, 1)),
  );
}
