import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/mentor/services/tools/schedule_lesson_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/fakes.dart' as shared_fakes;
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

/// Topic store whose read always fails, mirroring an unreadable Hive box.
class _FailingTopicRepository extends shared_fakes.FakeTopicRepository {
  @override
  Future<Result<Topic?>> get(String id) async =>
      Result.failure('topics box unavailable');
}

void main() {
  group('ScheduleLessonTool', () {
    late FakePlannerService planner;
    late shared_fakes.FakeTopicRepository topics;

    setUpAll(() async {
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() {
      topics = shared_fakes.FakeTopicRepository()
        ..addTopic(Topic(
          id: 't1',
          subjectId: 's1',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ));
      planner = FakePlannerService.withTopics(topicRepository: topics);
    });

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
        'a proposal made by one tool instance is confirmed by another '
        'sharing the gate (#3351)', () async {
      planner.scheduleResult = true;
      // A registry rebuild constructs a new tool around the same shared
      // gate; the pending proposal must survive that.
      final gate = ConfirmationGate();
      final toolBeforeRebuild = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );
      final toolAfterRebuild = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );
      final scheduledTime = DateTime.now();

      final proposal = await toolBeforeRebuild.execute(
        request(scheduledTime: scheduledTime),
      );
      final token = proposal['confirmationToken'] as String;

      final result = await toolAfterRebuild.execute(
        request(scheduledTime: scheduledTime, confirmationToken: token),
      );

      expect(result['success'], isTrue,
          reason: 'the token must remain confirmable across the rebuild');
      expect(result['confirmationToken'], isNull,
          reason: 'a successful confirmation must not silently re-propose');
      expect(planner.scheduleLessonCallCount, 1);
    });

    test('an expired token never schedules and returns a fresh proposal',
        () async {
      planner.scheduleResult = true;
      final clock = _AdvancingClock(DateTime(2026, 1, 1, 9));
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
        clock: clock,
        confirmationGate: ConfirmationGate(clock: clock),
      );
      final scheduledTime = DateTime(2026, 1, 2, 10);

      final proposal = await tool.execute(
        request(scheduledTime: scheduledTime),
      );
      final token = proposal['confirmationToken'] as String;

      // Move past the 15-minute proposal TTL before confirming. No new
      // proposal was created in between, so pruning-on-insert never runs:
      // the expiry must be enforced at confirmation time.
      clock.advance(const Duration(minutes: 16));

      final result = await tool.execute(
        request(scheduledTime: scheduledTime, confirmationToken: token),
      );

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result['confirmationToken'], isNot(equals(token)));
      expect(result['message'] as String, contains('expired'));
      expect(
        planner.scheduleLessonCallCount,
        0,
        reason: 'an expired token must never book a lesson',
      );

      // The expired token was removed, so replaying it cannot book either.
      await tool.execute(
        request(scheduledTime: scheduledTime, confirmationToken: token),
      );
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('a token confirmed within the TTL still books exactly once',
        () async {
      planner.scheduleResult = true;
      final clock = _AdvancingClock(DateTime(2026, 1, 1, 9));
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
        clock: clock,
        confirmationGate: ConfirmationGate(clock: clock),
      );
      final scheduledTime = DateTime(2026, 1, 2, 10);

      final proposal = await tool.execute(
        request(scheduledTime: scheduledTime),
      );
      final token = proposal['confirmationToken'] as String;

      // Exactly at the TTL the proposal has not yet exceeded it (mirrors
      // `ConfirmationGate.consume`, which expires only when age > TTL).
      clock.advance(const Duration(minutes: 15));

      final result = await tool.execute(
        request(scheduledTime: scheduledTime, confirmationToken: token),
      );

      expect(result['success'], isTrue);
      expect(planner.scheduleLessonCallCount, 1);
      expect(planner.lastScheduledTime, scheduledTime);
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

    test(
      'surfaces the planner failure reason (daily cap) to the model (#2025)',
      () async {
        const capReason =
            'Booking 120 minutes would exceed the daily study cap of '
            '180 minutes (90 minutes already planned that day)';
        planner.scheduleFailure = capReason;
        final tool = ScheduleLessonTool(
          plannerService: planner,
          localeName: 'en',
        );
        final scheduledTime = DateTime.now();

        final proposal = await tool.execute(
          request(scheduledTime: scheduledTime, durationMinutes: 120),
        );
        final token = proposal['confirmationToken'] as String;

        final result = await tool.execute(
          request(
            scheduledTime: scheduledTime,
            durationMinutes: 120,
            confirmationToken: token,
          ),
        );

        expect(result['success'], isFalse);
        expect(result['message'], contains(capReason),
            reason: 'the model must see why booking was refused so it can '
                'propose a shorter lesson or another day');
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

    test('rejects a past scheduledTime and never books (#2029)', () async {
      planner.scheduleResult = true;
      final clock = _AdvancingClock(DateTime(2026, 1, 10, 12));
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
        clock: clock,
      );

      final result = await tool.execute(
        request(scheduledTime: DateTime(2026, 1, 9, 12)),
      );

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue),
          reason: 'a past time must not even create a proposal');
      expect(result['confirmationToken'], isNull);
      expect(result['message'], isA<String>());
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('rejects a past scheduledTime even with a valid token (#2029)',
        () async {
      planner.scheduleResult = true;
      final clock = _AdvancingClock(DateTime(2026, 1, 10, 12));
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
        clock: clock,
      );

      final proposal = await tool.execute(
        request(scheduledTime: DateTime(2026, 1, 11, 12)),
      );
      final token = proposal['confirmationToken'] as String;

      final result = await tool.execute(
        request(
          scheduledTime: DateTime(2026, 1, 9, 12),
          confirmationToken: token,
        ),
      );

      expect(result['success'], isFalse);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('rejects a date-only scheduledTime instead of booking midnight '
        '(#2029)', () async {
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
        // Far future so only the missing time-of-day can reject it.
        'scheduledTime': '2030-12-16',
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('accepts a scheduledTime inside the past grace window', () async {
      final clock = _AdvancingClock(DateTime(2026, 1, 10, 12));
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
        clock: clock,
      );

      final result = await tool.execute(
        request(
          scheduledTime: clock.now().subtract(const Duration(seconds: 30)),
        ),
      );

      expect(result['requiresConfirmation'], isTrue,
          reason: 'a "now" proposal must survive execution latency');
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

    test('refuses an unknown topicId before proposing or scheduling',
        () async {
      planner.scheduleResult = true;
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute(request(topicId: 'ghost-topic'));

      expect(result['success'], isFalse);
      expect(result['message'], contains('Unknown topicId'));
      expect(result['requiresConfirmation'], isNot(isTrue),
          reason: 'a phantom topic must not even create a proposal');
      expect(result['confirmationToken'], isNull);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses a subjectId that does not belong to the topic', () async {
      planner.scheduleResult = true;
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute(request(subjectId: 'wrong-subject'));

      expect(result['success'], isFalse);
      expect(result['message'], contains('does not match topic'));
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses to propose when the topic read fails', () async {
      planner = FakePlannerService.withTopics(
        topicRepository: _FailingTopicRepository(),
      );
      final tool = ScheduleLessonTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute(request());

      expect(result['success'], isFalse);
      expect(result['message'], contains('Could not verify topic'));
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('an unknown topic never books even with a valid token', () async {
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

      // The topic disappears between proposal and confirmation: the token
      // matches, but the booking must still be refused.
      topics.removeTopic('t1');

      final result = await tool.execute(
        request(scheduledTime: scheduledTime, confirmationToken: token),
      );

      expect(result['success'], isFalse);
      expect(result['message'], contains('Unknown topicId'));
      expect(planner.scheduleLessonCallCount, 0);
    });
  });
}
