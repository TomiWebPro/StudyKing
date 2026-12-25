import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/mentor/services/tools/schedule_lesson_tool.dart';
import 'package:studyking/features/planner/services/action_executor.dart';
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

/// Scripted [LlmService] that feeds deterministic agent responses to the real
/// [AgentLoop] parser, so a "model-only loop" can be exercised without a
/// network call.
class _ScriptedLlmService extends LlmService {
  final List<String> _script;

  _ScriptedLlmService(List<String> script)
      : _script = List<String>.of(script),
        super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'fake-key-for-model-only-loop',
          ),
        );

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    if (_script.isEmpty) return Result.success('done');
    return Result.success(_script.removeAt(0));
  }
}

void main() {
  group('ScheduleLessonTool', () {
    late FakePlannerService planner;
    late shared_fakes.FakeTopicRepository topics;
    late FakePendingActionRepository pendingRepo;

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
      planner = FakePlannerService.withTopics(topicRepository: topics)
        ..studentIdOverride = 'student-1';
      pendingRepo = FakePendingActionRepository();
    });

    ScheduleLessonTool buildTool({Clock? clock}) => ScheduleLessonTool(
      plannerService: planner,
      localeName: 'en',
      clock: clock,
      pendingActionRepo: pendingRepo,
    );

    Map<String, dynamic> request({
      String topicId = 't1',
      String topicTitle = 'Algebra',
      String subjectId = 's1',
      DateTime? scheduledTime,
      Object? durationMinutes,
    }) {
      return {
        'topicId': topicId,
        'topicTitle': topicTitle,
        'subjectId': subjectId,
        'scheduledTime':
            (scheduledTime ?? DateTime.now().add(const Duration(hours: 2)))
                .toIso8601String(),
        if (durationMinutes != null) 'durationMinutes': durationMinutes,
      };
    }

    test('first call records a UI-bound pending action and never schedules',
        () async {
      final tool = buildTool();
      final scheduledTime = DateTime.now().add(const Duration(hours: 2));

      final result = await tool.execute(request(scheduledTime: scheduledTime));

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result['confirmationToken'], isNull,
          reason: 'the model must never receive a consumable token');
      expect(result['pendingActionId'], isA<String>());
      expect(result['proposal'], isA<Map<String, dynamic>>());
      expect(planner.scheduleLessonCallCount, 0,
          reason: 'a proposal must never reach the planner');
      expect(pendingRepo.actions, hasLength(1));

      final action = pendingRepo.actions.values.single;
      expect(action.studentId, 'student-1');
      expect(action.actionType, 'schedule');
      expect(action.topicTitle, 'Algebra');
      expect(action.payload['tool'], 'schedule_lesson');
      expect(action.payload['topicId'], 't1');
      expect(action.payload['subjectId'], 's1');
      expect(action.payload['scheduledTime'],
          scheduledTime.toIso8601String());
      expect(action.payload['durationMinutes'], 30);
      expect(action.payload['confirmationToken'], isNull);
    });

    test('re-proposing the same request reuses the pending action', () async {
      final tool = buildTool();
      final scheduledTime = DateTime.now().add(const Duration(hours: 2));

      final first = await tool.execute(request(scheduledTime: scheduledTime));
      final second = await tool.execute(request(scheduledTime: scheduledTime));

      expect(pendingRepo.actions, hasLength(1),
          reason: 'a chatty model must not flood the student with duplicates');
      expect(second['pendingActionId'], first['pendingActionId']);
    });

    test(
        'a proposal made by one tool instance is reused by a rebuilt one '
        '(#3351)', () async {
      // A registry rebuild constructs a new tool around the same shared
      // pending-action store; the proposal must survive that.
      final toolBeforeRebuild = buildTool();
      final scheduledTime = DateTime.now().add(const Duration(hours: 2));

      final proposal =
          await toolBeforeRebuild.execute(request(scheduledTime: scheduledTime));
      final toolAfterRebuild = buildTool();
      final reProposal =
          await toolAfterRebuild.execute(request(scheduledTime: scheduledTime));

      expect(reProposal['pendingActionId'], proposal['pendingActionId'],
          reason: 'the rebuild must reuse the recorded proposal');
      expect(pendingRepo.actions, hasLength(1),
          reason: 'the rebuild must never silently record a duplicate');
    });

    test('a different time is queued as a separate action', () async {
      final tool = buildTool();
      final scheduledTime = DateTime.now().add(const Duration(hours: 2));

      await tool.execute(request(scheduledTime: scheduledTime));
      await tool.execute(
        request(scheduledTime: scheduledTime.add(const Duration(hours: 1))),
      );

      expect(pendingRepo.actions, hasLength(2));
    });

    test('proposals made in quick succession never share an id', () async {
      final tool = buildTool();
      final scheduledTime = DateTime.now().add(const Duration(hours: 2));

      for (var hour = 0; hour < 20; hour++) {
        await tool.execute(
          request(scheduledTime: scheduledTime.add(Duration(hours: hour))),
        );
      }

      expect(pendingRepo.actions, hasLength(20));
    });

    test('a different duration is queued as a separate action', () async {
      final tool = buildTool();
      final scheduledTime = DateTime.now().add(const Duration(hours: 2));

      await tool.execute(request(scheduledTime: scheduledTime));
      await tool.execute(
        request(scheduledTime: scheduledTime, durationMinutes: 45),
      );

      expect(pendingRepo.actions, hasLength(2));
    });

    test('a model-only loop cannot book schedule_lesson', () async {
      final tool = buildTool();
      final scheduledTime =
          DateTime.now().add(const Duration(hours: 2)).toIso8601String();
      final registry = ToolRegistry()..register(tool);
      final llm = _ScriptedLlmService([
        'TOOL_CALL: schedule_lesson\n'
            'ARGUMENTS: {"topicId": "t1", "topicTitle": "Algebra", '
            '"subjectId": "s1", "scheduledTime": "$scheduledTime"}',
        'TOOL_CALL: schedule_lesson\n'
            'ARGUMENTS: {"topicId": "t1", "topicTitle": "Algebra", '
            '"subjectId": "s1", "scheduledTime": "$scheduledTime", '
            '"confirmationToken": "invented-token"}',
        'Your lesson is booked.',
      ]);
      final loop = AgentLoop(
        llmService: llm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Book Algebra tomorrow at 10.',
        studentId: 'student-1',
        systemPrompt: 'You are an academic mentor.',
      );

      expect(response.toolCalls, hasLength(2),
          reason: 'the model iterated and re-called the tool with a token');
      expect(planner.scheduleLessonCallCount, 0,
          reason: 'without a UI confirmation event nothing may be booked');
      expect(pendingRepo.actions, hasLength(1));
    });

    test('accepting the pending action in the UI books exactly once',
        () async {
      final tool = buildTool();
      final scheduledTime = DateTime.now().add(const Duration(hours: 2));

      await tool.execute(
        request(scheduledTime: scheduledTime, durationMinutes: 45),
      );
      final action = pendingRepo.actions.values.single;

      final executor = ActionExecutor(plannerService: planner);
      final result = await executor.execute(action);

      expect(result.isSuccess, isTrue);
      expect(planner.scheduleLessonCallCount, 1);
      expect(planner.lastScheduledTime, scheduledTime);
      expect(planner.lastScheduledDurationMinutes, 45);
    });

    test('refuses to propose when the student id is unavailable', () async {
      planner.studentIdOverride = '';
      final tool = buildTool();

      final result = await tool.execute(request());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses to propose when the pending store cannot be opened',
        () async {
      pendingRepo.failOnInit = true;
      final tool = buildTool();

      final result = await tool.execute(request());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses to propose when pending actions cannot be read', () async {
      pendingRepo.failOnGetPending = true;
      final tool = buildTool();

      final result = await tool.execute(request());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses to propose when the pending action cannot be saved',
        () async {
      pendingRepo.failOnCreate = true;
      final tool = buildTool();

      final result = await tool.execute(request());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('parses a stringified durationMinutes into the proposal', () async {
      final tool = buildTool();

      await tool.execute(request(durationMinutes: '45'));

      final action = pendingRepo.actions.values.single;
      expect(action.payload['durationMinutes'], 45);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('accepts boundary durationMinutes=240', () async {
      final tool = buildTool();

      final result = await tool.execute(request(durationMinutes: 240));

      expect(result['requiresConfirmation'], isTrue);
      final action = pendingRepo.actions.values.single;
      expect(action.payload['durationMinutes'], 240);
    });

    for (final badDuration in [0, -30, 241]) {
      test(
        'rejects out-of-range durationMinutes=$badDuration without '
        'proposing or scheduling',
        () async {
          final tool = buildTool();

          final result = await tool.execute(
            request(durationMinutes: badDuration),
          );

          expect(result['success'], isFalse);
          expect(result['message'], contains('durationMinutes'));
          expect(result['message'], contains('240'));
          expect(result['requiresConfirmation'], isNot(isTrue),
              reason: 'an invalid duration must not create a proposal');
          expect(pendingRepo.actions, isEmpty);
          expect(planner.scheduleLessonCallCount, 0);
        },
      );
    }

    test('returns validation failure for a relative date string', () async {
      final tool = buildTool();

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
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('returns validation failure for a non-ISO date string', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
        'scheduledTime': 'not-a-date',
      });

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('rejects a past scheduledTime and never proposes (#2029)', () async {
      final clock = _AdvancingClock(DateTime(2026, 1, 10, 12));
      final tool = buildTool(clock: clock);

      final result = await tool.execute(
        request(scheduledTime: DateTime(2026, 1, 9, 12)),
      );

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue),
          reason: 'a past time must not even create a proposal');
      expect(result['confirmationToken'], isNull);
      expect(result['message'], isA<String>());
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('rejects a date-only scheduledTime instead of proposing midnight '
        '(#2029)', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
        // Far future so only the missing time-of-day can reject it.
        'scheduledTime': '2030-12-16',
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('accepts a scheduledTime inside the past grace window', () async {
      final clock = _AdvancingClock(DateTime(2026, 1, 10, 12));
      final tool = buildTool(clock: clock);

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
      final tool = buildTool();

      final result = await tool.execute({
        'topicId': 't1',
        'topicTitle': 'Algebra',
        'subjectId': 's1',
      });

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('returns validation failure when a required field is empty', () async {
      final tool = buildTool();

      final result = await tool.execute(request(topicTitle: ''));

      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses an unknown topicId before proposing or scheduling',
        () async {
      final tool = buildTool();

      final result = await tool.execute(request(topicId: 'ghost-topic'));

      expect(result['success'], isFalse);
      expect(result['message'], contains('Unknown topicId'));
      expect(result['requiresConfirmation'], isNot(isTrue),
          reason: 'a phantom topic must not even create a proposal');
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses a subjectId that does not belong to the topic', () async {
      final tool = buildTool();

      final result = await tool.execute(request(subjectId: 'wrong-subject'));

      expect(result['success'], isFalse);
      expect(result['message'], contains('does not match topic'));
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });

    test('refuses to propose when the topic read fails', () async {
      planner = FakePlannerService.withTopics(
        topicRepository: _FailingTopicRepository(),
      )..studentIdOverride = 'student-1';
      final tool = buildTool();

      final result = await tool.execute(request());

      expect(result['success'], isFalse);
      expect(result['message'], contains('Could not verify topic'));
      expect(result['requiresConfirmation'], isNot(isTrue));
      expect(pendingRepo.actions, isEmpty);
      expect(planner.scheduleLessonCallCount, 0);
    });
  });
}
