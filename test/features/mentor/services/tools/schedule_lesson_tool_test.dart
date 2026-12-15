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

        final result = await tool.execute(
          request(scheduledTime: scheduledTime, confirmationToken: token),
        );

        expect(result['success'], isTrue);
        expect(result['message'], isA<String>());
        expect(planner.scheduleLessonCallCount, 1);
        expect(planner.lastScheduledTime, scheduledTime);
      },
    );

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

      final first = await tool.execute(
        request(scheduledTime: scheduledTime, confirmationToken: token),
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
      final confirmed = await tool.execute(
        request(
          scheduledTime: proposedTime.add(const Duration(hours: 1)),
          confirmationToken: editedToken,
        ),
      );
      expect(confirmed['success'], isTrue);
      expect(planner.scheduleLessonCallCount, 1);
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

        final result = await tool.execute(
          request(scheduledTime: scheduledTime, confirmationToken: token),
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

      final result = await tool.execute(
        request(
          scheduledTime: scheduledTime,
          durationMinutes: '45',
          confirmationToken: token,
        ),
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

      final result = await tool.execute(
        request(
          scheduledTime: scheduledTime,
          durationMinutes: 240,
          confirmationToken: token,
        ),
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

    test(
      'confirmed proposal overlapping an existing lesson is rejected (#1243)',
      () async {
        planner.scheduleResult = true;
        planner.hasConflict = true;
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
          request(scheduledTime: scheduledTime, confirmationToken: token),
        );

        expect(result['success'], isFalse);
        expect(
          result['message'],
          lookupAppLocalizations(
            const Locale('en'),
          ).toolScheduleLessonConflict,
        );
        expect(planner.hasSchedulingConflictCallCount, 1);
        expect(planner.lastConflictStartTime, scheduledTime);
        expect(planner.lastConflictDurationMinutes, equals(30));
        expect(
          planner.scheduleLessonCallCount,
          0,
          reason: 'an overlapping confirmed proposal must never book',
        );
      },
    );

    test(
      'non-overlapping confirmed proposal still books after the check (#1243)',
      () async {
        planner.scheduleResult = true;
        planner.hasConflict = false;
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
          request(scheduledTime: scheduledTime, confirmationToken: token),
        );

        expect(result['success'], isTrue);
        expect(planner.hasSchedulingConflictCallCount, 1);
        expect(planner.scheduleLessonCallCount, 1);
      },
    );

    test(
      'conflict-check failure refuses to book (#1243)',
      () async {
        planner.scheduleResult = true;
        planner.hasConflictShouldFail = true;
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
          request(scheduledTime: scheduledTime, confirmationToken: token),
        );

        expect(result['success'], isFalse);
        expect(
          result['message'],
          lookupAppLocalizations(
            const Locale('en'),
          ).toolScheduleLessonFail,
        );
        expect(planner.hasSchedulingConflictCallCount, 1);
        expect(
          planner.scheduleLessonCallCount,
          0,
          reason: 'booking blind after a failed check could double-book',
        );
      },
    );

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
