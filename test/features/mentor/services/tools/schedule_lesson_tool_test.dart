import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/features/mentor/services/tools/schedule_lesson_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'test_helpers.dart';

void main() {
  group('ScheduleLessonTool', () {
    late FakePlannerService planner;

    setUpAll(() async {
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() => planner = FakePlannerService());

    Map<String, dynamic> request({
      String topicId = 't1',
      String topicTitle = 'Algebra',
      String subjectId = 's1',
      DateTime? scheduledTime,
      Object? durationMinutes,
      String? confirmationToken,
    }) {
      return {
        'topicId': topicId,
        'topicTitle': topicTitle,
        'subjectId': subjectId,
        'scheduledTime': (scheduledTime ?? DateTime.now()).toIso8601String(),
        if (durationMinutes != null) 'durationMinutes': durationMinutes,
        if (confirmationToken != null) 'confirmationToken': confirmationToken,
      };
    }

    /// Records the student tapping Confirm in the app UI, then replays the
    /// tool call with the confirmed token.
    Future<Map<String, dynamic>> confirmAndExecute(
      ScheduleLessonTool tool,
      Map<String, dynamic> Function(String token) buildRequest,
      String token,
    ) async {
      expect(tool.confirmProposal(token), isTrue,
          reason: 'a live proposal must be confirmable in the UI');
      return tool.execute(buildRequest(token));
    }

    test('first call proposes and never schedules', () async {
      planner.scheduleResult = true;
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );
      final scheduledTime = DateTime.now();

      final result = await tool.execute(request(scheduledTime: scheduledTime));

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result['confirmationToken'], isA<String>());
      expect(result['confirmationToken'] as String, isNotEmpty);
      expect(result['proposal'], isA<Map<String, dynamic>>());
      expect(planner.scheduleLessonCallCount, 0);
    });

    test(
      'confirmed token schedules exactly once with the proposed values',
      () async {
        planner.scheduleResult = true;
        final tool = ScheduleLessonTool(
          plannerService: planner,
          localeName: 'en',
        );
        final scheduledTime = DateTime.now();

        final proposal = await tool.execute(
          request(scheduledTime: scheduledTime),
        );
        final token = proposal['confirmationToken'] as String;

        final result = await confirmAndExecute(
          tool,
          (t) => request(scheduledTime: scheduledTime, confirmationToken: t),
          token,
        );

        expect(result['success'], isTrue);
        expect(result['message'], isA<String>());
        expect(planner.scheduleLessonCallCount, 1);
        expect(planner.lastScheduledTime, scheduledTime);
      },
    );

    test(
      'a model-echoed token without UI confirmation books nothing',
      () async {
        planner.scheduleResult = true;
        final tool = ScheduleLessonTool(
          plannerService: planner,
          localeName: 'en',
        );
        final scheduledTime = DateTime.now();

        final proposal = await tool.execute(
          request(scheduledTime: scheduledTime),
        );
        final token = proposal['confirmationToken'] as String;

        // Same-turn self-confirmation: the model echoes the token back
        // without any student tap in the UI. Nothing may be booked.
        final echoed = await tool.execute(
          request(scheduledTime: scheduledTime, confirmationToken: token),
        );

        expect(echoed['success'], isFalse);
        expect(echoed['requiresConfirmation'], isTrue);
        expect(planner.scheduleLessonCallCount, 0);

        // The refused proposal survives, so a later real UI confirmation
        // plus retry still books exactly once.
        final confirmed = await confirmAndExecute(
          tool,
          (t) => request(scheduledTime: scheduledTime, confirmationToken: t),
          token,
        );
        expect(confirmed['success'], isTrue);
        expect(planner.scheduleLessonCallCount, 1);
      },
    );

    test('confirmProposal returns false for an unknown token', () async {
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      expect(tool.confirmProposal('not-a-real-token'), isFalse);
    });

    test('a confirmation token is single-use', () async {
      planner.scheduleResult = true;
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );
      final scheduledTime = DateTime.now();

      final proposal = await tool.execute(
        request(scheduledTime: scheduledTime),
      );
      final token = proposal['confirmationToken'] as String;

      final first = await confirmAndExecute(
        tool,
        (t) => request(scheduledTime: scheduledTime, confirmationToken: t),
        token,
      );
      expect(first['success'], isTrue);
      expect(planner.scheduleLessonCallCount, 1);

      final replay = await tool.execute(
        request(scheduledTime: scheduledTime, confirmationToken: token),
      );
      expect(replay['requiresConfirmation'], isTrue);
      expect(replay['confirmationToken'], isNot(equals(token)));
      expect(
        planner.scheduleLessonCallCount,
        1,
        reason: 'replaying a consumed token must not double-book',
      );
    });

    test(
      'unknown token does not schedule and returns a fresh proposal',
      () async {
        final tool = ScheduleLessonTool(
          plannerService: planner,
          localeName: 'en',
        );

        final result = await tool.execute(
          request(confirmationToken: 'not-a-real-token'),
        );

        expect(result['requiresConfirmation'], isTrue);
        expect(result['confirmationToken'], isNot(equals('not-a-real-token')));
        expect(planner.scheduleLessonCallCount, 0);
      },
    );

    test('editing the proposal invalidates the original token', () async {
      planner.scheduleResult = true;
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );
      final proposedTime = DateTime.now();

      final proposal = await tool.execute(request(scheduledTime: proposedTime));
      final token = proposal['confirmationToken'] as String;

      final edited = await tool.execute(
        request(
          scheduledTime: proposedTime.add(const Duration(hours: 1)),
          confirmationToken: token,
        ),
      );

      expect(edited['requiresConfirmation'], isTrue);
      expect(
        planner.scheduleLessonCallCount,
        0,
        reason: 'a token for a different time must never book',
      );

      // The stale token is gone; the edited proposal now needs its own token.
      final editedToken = edited['confirmationToken'] as String;
      final confirmed = await confirmAndExecute(
        tool,
        (t) => request(
          scheduledTime: proposedTime.add(const Duration(hours: 1)),
          confirmationToken: t,
        ),
        editedToken,
      );
      expect(confirmed['success'], isTrue);
      expect(planner.scheduleLessonCallCount, 1);
    });

    test(
      'a UI-confirmed token mismatched to edited arguments is discarded',
      () async {
        planner.scheduleResult = true;
        final tool = ScheduleLessonTool(
          plannerService: planner,
          localeName: 'en',
        );
        final proposedTime = DateTime.now();

        final proposal = await tool.execute(
          request(scheduledTime: proposedTime),
        );
        final token = proposal['confirmationToken'] as String;
        expect(tool.confirmProposal(token), isTrue);

        // Student confirmed, but the model edited the time: the mismatch
        // branch must refuse and discard the token (no booking).
        final mismatched = await tool.execute(
          request(
            scheduledTime: proposedTime.add(const Duration(hours: 1)),
            confirmationToken: token,
          ),
        );

        expect(mismatched['success'], isFalse);
        expect(mismatched['requiresConfirmation'], isTrue);
        expect(planner.scheduleLessonCallCount, 0);

        // The discarded token cannot be reused even with the original
        // arguments, and is no longer confirmable.
        final retry = await tool.execute(
          request(
            scheduledTime: proposedTime,
            confirmationToken: token,
          ),
        );
        expect(retry['success'], isFalse);
        expect(planner.scheduleLessonCallCount, 0);
        expect(tool.confirmProposal(token), isFalse);
      },
    );

    test('oldest pending proposal is evicted beyond the pending cap',
        () async {
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );
      final base = DateTime(2026, 1, 1, 9);

      // _maxPendingProposals is 32; the 33rd proposal evicts the oldest.
      String? firstToken;
      String? lastToken;
      for (var i = 0; i < 33; i++) {
        final proposal = await tool.execute(
          request(
            scheduledTime: base.add(Duration(minutes: i)),
          ),
        );
        final token = proposal['confirmationToken'] as String;
        firstToken ??= token;
        lastToken = token;
      }

      expect(
        tool.confirmProposal(firstToken!),
        isFalse,
        reason: 'evicted proposals can no longer be confirmed',
      );
      expect(tool.confirmProposal(lastToken!), isTrue);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test(
      'reports failure when the confirmed scheduling does not succeed',
      () async {
        planner.scheduleResult = false;
        final tool = ScheduleLessonTool(
          plannerService: planner,
          localeName: 'en',
        );
        final scheduledTime = DateTime.now();

        final proposal = await tool.execute(
          request(scheduledTime: scheduledTime),
        );
        final token = proposal['confirmationToken'] as String;

        final result = await confirmAndExecute(
          tool,
          (t) => request(scheduledTime: scheduledTime, confirmationToken: t),
          token,
        );

        expect(result['success'], isFalse);
        expect(result['message'], isA<String>());
        expect(planner.scheduleLessonCallCount, 1);
      },
    );

    test('parses a stringified durationMinutes without throwing', () async {
      planner.scheduleResult = true;
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );
      final scheduledTime = DateTime.now();

      final proposal = await tool.execute(
        request(scheduledTime: scheduledTime, durationMinutes: '45'),
      );
      final token = proposal['confirmationToken'] as String;

      final result = await confirmAndExecute(
        tool,
        (t) => request(
          scheduledTime: scheduledTime,
          durationMinutes: '45',
          confirmationToken: t,
        ),
        token,
      );

      // The LLM emitted "45" as a string; the parsed value
      // must reach the planner service.
      expect(result['success'], isTrue);
      expect(planner.scheduleLessonCallCount, 1);
      expect(planner.lastScheduledDurationMinutes, equals(45));
    });

    for (final badDuration in [0, -30, 241]) {
      test(
        'rejects out-of-range durationMinutes=$badDuration without '
        'proposing or scheduling',
        () async {
          final tool = ScheduleLessonTool(
            plannerService: planner,
            localeName: 'en',
          );

          final result = await tool.execute(
            request(durationMinutes: badDuration),
          );

          expect(result['success'], isFalse);
          expect(result['message'], contains('durationMinutes'));
          expect(result['message'], contains('240'));
          expect(result['requiresConfirmation'], isNot(isTrue),
              reason: 'an invalid duration must not create a proposal');
          expect(planner.scheduleLessonCallCount, 0);
        },
      );
    }

    test(
      'confirmed call with an out-of-range duration never schedules',
      () async {
        planner.scheduleResult = true;
        final tool = ScheduleLessonTool(
          plannerService: planner,
          localeName: 'en',
        );
        final scheduledTime = DateTime.now();

        final proposal = await tool.execute(
          request(scheduledTime: scheduledTime),
        );
        final token = proposal['confirmationToken'] as String;

        final result = await tool.execute(
          request(
            scheduledTime: scheduledTime,
            durationMinutes: 999,
            confirmationToken: token,
          ),
        );

        expect(result['success'], isFalse);
        expect(result['message'], contains('durationMinutes'));
        expect(planner.scheduleLessonCallCount, 0);
      },
    );

    test('accepts boundary durationMinutes=240', () async {
      planner.scheduleResult = true;
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );
      final scheduledTime = DateTime.now();

      final proposal = await tool.execute(
        request(scheduledTime: scheduledTime, durationMinutes: 240),
      );
      final token = proposal['confirmationToken'] as String;

      final result = await confirmAndExecute(
        tool,
        (t) => request(
          scheduledTime: scheduledTime,
          durationMinutes: 240,
          confirmationToken: t,
        ),
        token,
      );

      expect(result['success'], isTrue);
      expect(planner.scheduleLessonCallCount, 1);
      expect(planner.lastScheduledDurationMinutes, equals(240));
    });

    test('returns validation failure for a relative date string', () async {
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
        'scheduledTime': 'tomorrow 5pm',
      });

      expect(result['success'], isFalse);
      expect(
        result['message'],
        lookupAppLocalizations(
          const Locale('en'),
        ).toolScheduleLessonInvalidTime,
      );
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('returns validation failure for a non-ISO date string', () async {
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
        'scheduledTime': 'not-a-date',
      });

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('returns validation failure when scheduledTime is missing', () async {
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
      });

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('returns validation failure when a required field is empty', () async {
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute(request(topicTitle: ''));

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(planner.scheduleLessonCallCount, 0);
    });
  });
}
