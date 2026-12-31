import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/mentor/services/tools/lesson_change_tools.dart';
import 'package:studyking/features/mentor/services/tools/student_confirmed_tool.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../../../../helpers/fakes.dart' as shared;

class _FixedClock implements Clock {
  final DateTime _now;

  _FixedClock(this._now);

  @override
  DateTime now() => _now;
}

/// The shared fake keeps the status rules but cannot create.
class _PendingActions extends shared.FakePendingActionRepository {
  @override
  Future<Result<void>> create(PendingActionModel action) async {
    addAction(action);
    return Result.success(null);
  }

  Future<Set<String>> pendingIds() async => {
        for (final action in (await getPending('student-1')).data!) action.id,
      };
}

void main() {
  // Far ahead: accepting compares the new time with the real clock as well.
  final now = DateTime(2099, 3, 2, 9);
  final start = DateTime(2099, 3, 3, 15);
  final l10n = AppLocalizationsEn();

  late shared.FakeSessionRepository sessions;
  late _PendingActions actions;
  late PlannerService planner;
  late RescheduleLessonTool reschedule;
  late CancelLessonTool cancel;

  Session lesson({
    String id = 'lesson-1',
    String studentId = 'student-1',
    DateTime? at,
    SessionStatus status = SessionStatus.planned,
    String? topicId = 'topic-1',
  }) =>
      Session(
        id: id,
        studentId: studentId,
        subjectId: 'maths',
        topicId: topicId,
        startTime: at ?? start,
        plannedDurationMinutes: 45,
        type: SessionType.tutoring,
        status: status,
        tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
      );

  setUp(() {
    sessions = shared.FakeSessionRepository(seed: [lesson()]);
    actions = _PendingActions();
    late List<AgentTool> tools;
    planner = PlannerService(
      localeName: 'en',
      fixedStudentId: 'student-1',
      clock: _FixedClock(now),
      sessionRepo: sessions,
      pendingActionRepo: actions,
      topicRepository: shared.FakeTopicRepository()
        ..addTopic(Topic(
          id: 'topic-1',
          subjectId: 'maths',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        )),
      dailyCapMinutesProvider: () => 0,
      applyToolChange: (action) =>
          StudentConfirmedTool.applyAccepted(tools, action),
    );
    final proposals = PendingProposalBox(
      repository: actions,
      studentId: () => 'student-1',
    );
    reschedule =
        RescheduleLessonTool(proposals: proposals, plannerService: planner);
    cancel = CancelLessonTool(
      proposals: proposals,
      plannerService: planner,
      localeName: 'en',
    );
    tools = [reschedule, cancel];
  });

  Future<Session> stored([String id = 'lesson-1']) async =>
      (await sessions.get(id)).data!;

  group('reschedule_lesson (#4129)', () {
    test('moves the lesson in place once the student accepts', () async {
      final result = await reschedule.execute({
        'sessionId': 'lesson-1',
        'newTime': '2099-03-04T18:00:00',
      });

      expect(result['requiresConfirmation'], isTrue);
      expect((await stored()).startTime, start,
          reason: 'a proposal alone moves nothing');

      final accepted =
          await planner.acceptPendingAction(result['pendingActionId'] as String);

      expect(accepted.data, isTrue, reason: accepted.error);
      expect(sessions.sessions, hasLength(1),
          reason: 'moving a lesson must not book a second one');
      final moved = await stored();
      expect(moved.startTime, DateTime(2099, 3, 4, 18));
      expect(moved.plannedDurationMinutes, 45);
      expect(moved.status, SessionStatus.planned);
    });

    test('a newer wish replaces the open proposal', () async {
      await reschedule.execute({
        'sessionId': 'lesson-1',
        'newTime': '2099-03-04T18:00:00',
      });
      final newer = await reschedule.execute({
        'sessionId': 'lesson-1',
        'newTime': '2099-03-05T18:00:00',
        'durationMinutes': 60,
      });

      expect(await actions.pendingIds(), {newer['pendingActionId']});
      await planner.acceptPendingAction(newer['pendingActionId'] as String);
      final moved = await stored();
      expect(moved.startTime, DateTime(2099, 3, 5, 18));
      expect(moved.plannedDurationMinutes, 60);
    });

    test('a lesson moved meanwhile stays where the student put it', () async {
      final result = await reschedule.execute({
        'sessionId': 'lesson-1',
        'newTime': '2099-03-04T18:00:00',
      });
      final elsewhere = DateTime(2099, 3, 6, 10);
      await sessions.save('lesson-1', lesson(at: elsewhere));

      final accepted =
          await planner.acceptPendingAction(result['pendingActionId'] as String);

      expect(accepted.error, l10n.rescheduleChangedSinceProposal);
      expect((await stored()).startTime, elsewhere);
      expect(await actions.pendingIds(), isEmpty);
    });

    test('refuses times that are past, incomplete or unreadable', () async {
      for (final time in [
        '2099-03-02T08:59:00',
        '2099-03-04',
        'tomorrow evening',
        '',
      ]) {
        final result = await reschedule
            .execute({'sessionId': 'lesson-1', 'newTime': time});
        expect(result['success'], isFalse);
        expect(result['requiresConfirmation'], isNull, reason: '"$time"');
      }
      expect(await actions.pendingIds(), isEmpty);
    });

    test('refuses a duration outside the bounds of a lesson', () async {
      for (final minutes in [0, 100000, 'long']) {
        final result = await reschedule.execute({
          'sessionId': 'lesson-1',
          'newTime': '2099-03-04T18:00:00',
          'durationMinutes': minutes,
        });
        expect(result['error'], contains('durationMinutes'),
            reason: '$minutes');
      }
      expect(await actions.pendingIds(), isEmpty);
    });

    test('refuses an occupied time, but not the lesson\'s own', () async {
      await sessions.save(
          'lesson-2', lesson(id: 'lesson-2', at: DateTime(2099, 3, 4, 18)));

      final occupied = await reschedule.execute({
        'sessionId': 'lesson-1',
        'newTime': '2099-03-04T18:15:00',
      });
      expect(occupied['error'], contains('another lesson'));

      final shifted = await reschedule.execute({
        'sessionId': 'lesson-1',
        'newTime': '2099-03-03T15:15:00',
      });
      expect(shifted['requiresConfirmation'], isTrue);
    });

    test('refuses a lesson that has no topic to book', () async {
      await sessions.save('lesson-1', lesson(topicId: null));

      final result = await reschedule.execute({
        'sessionId': 'lesson-1',
        'newTime': '2099-03-04T18:00:00',
      });

      expect(result['success'], isFalse);
      expect(await actions.pendingIds(), isEmpty);
    });
  });

  group('cancel_lesson (#4129)', () {
    test('cancels the lesson once the student accepts', () async {
      final result = await cancel.execute({'sessionId': 'lesson-1'});

      expect(result['requiresConfirmation'], isTrue);
      expect((await stored()).status, SessionStatus.planned);

      final accepted =
          await planner.acceptPendingAction(result['pendingActionId'] as String);

      expect(accepted.data, isTrue, reason: accepted.error);
      expect((await stored()).status, SessionStatus.cancelled);
    });

    test('a lesson moved after the proposal is not cancelled', () async {
      final result = await cancel.execute({'sessionId': 'lesson-1'});
      await sessions.save('lesson-1', lesson(at: DateTime(2099, 3, 6, 10)));

      final accepted =
          await planner.acceptPendingAction(result['pendingActionId'] as String);

      expect(accepted.error, l10n.cancelChangedSinceProposal);
      expect((await stored()).status, SessionStatus.planned);
      expect(await actions.pendingIds(), isEmpty);
    });

    test('checks the start again when the change is applied', () async {
      final result = await cancel.applyConfirmed({
        'sessionId': 'lesson-1',
        'scheduledTime': '2099-03-03T14:00:00.000',
      });

      expect(result['success'], isFalse);
      expect(result['message'], l10n.cancelChangedSinceProposal);
      expect((await stored()).status, SessionStatus.planned);
    });
  });

  test('only an upcoming lesson of the student can be changed', () async {
    await sessions.save(
      'other',
      lesson(id: 'other', studentId: 'student-2', at: DateTime(2099, 3, 7, 9)),
    );
    await sessions.save(
      'running',
      lesson(id: 'running', at: now, status: SessionStatus.inProgress),
    );
    await sessions.save(
      'done',
      lesson(
        id: 'done',
        at: DateTime(2099, 2, 1),
        status: SessionStatus.completed,
      ),
    );

    for (final id in ['invented', '', 'other', 'running', 'done']) {
      for (final result in [
        await reschedule
            .execute({'sessionId': id, 'newTime': '2099-03-04T18:00:00'}),
        await cancel.execute({'sessionId': id}),
      ]) {
        expect(result['success'], isFalse, reason: id);
        expect(result['requiresConfirmation'], isNull, reason: id);
        expect(result['upcomingLessons'],
            contains(containsPair('sessionId', 'lesson-1')));
        expect(jsonEncode(result['upcomingLessons']),
            isNot(contains('"other"')),
            reason: 'lessons of another student are never named');
      }
    }
    expect(await actions.pendingIds(), isEmpty);
  });
}
