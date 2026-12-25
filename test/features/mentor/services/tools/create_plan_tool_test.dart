import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/features/mentor/services/tools/create_plan_tool.dart';
import 'test_helpers.dart';

/// Scripted [LlmService] that feeds deterministic agent responses to the real
/// [AgentLoop] parser, so a "model-only loop" can be exercised without a
/// network call.
class _ScriptedLlmService extends LlmService {
  final List<String> _script;
  int chatCalls = 0;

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
    chatCalls++;
    if (_script.isEmpty) return Result.success('done');
    return Result.success(_script.removeAt(0));
  }
}

void main() {
  group('CreatePlanTool', () {
    late FakePlannerService planner;
    late FakePendingActionRepository pendingRepo;
    late CreatePlanTool tool;

    setUp(() {
      planner = FakePlannerService(sampleLearningPlan())
        ..studentIdOverride = 'student-1';
      pendingRepo = FakePendingActionRepository();
      tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
        pendingActionRepo: pendingRepo,
      );
    });

    Map<String, dynamic> proposalArgs() => {
          'course': 'Mathematics',
          'daysValue': 7,
          'hoursValue': 2,
        };

    test('first call records a UI-bound pending action, never a plan', () async {
      final result = await tool.execute(proposalArgs());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result['confirmationToken'], isNull,
          reason: 'the model must never receive a consumable token');
      expect(result['pendingActionId'], isA<String>());
      expect(planner.generatePlanCallCount, equals(0),
          reason: 'a proposal must never reach the planner');
      expect(planner.activePlanId, isNull);
      expect(pendingRepo.actions, hasLength(1));

      final action = pendingRepo.actions.values.single;
      expect(action.studentId, equals('student-1'));
      expect(action.actionType, equals('createPlan'));
      expect(action.payload['tool'], equals('create_plan'));
      expect(action.payload['args'], equals({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
        'replaceExisting': false,
      }));
      expect(action.payload['expectedActivePlanId'], equals(''));
      expect(action.payload['activePlanAtProposal'], equals(''));
    });

    test('proposal is bound to the active plan it would replace', () async {
      planner.activePlanId = 'plan-A';

      final result = await tool.execute({...proposalArgs(), 'replaceExisting': true});

      expect(result['requiresConfirmation'], isTrue);
      expect(result['existingPlanId'], equals('plan-A'));
      final action = pendingRepo.actions.values.single;
      expect(action.payload['expectedActivePlanId'], equals('plan-A'),
          reason: 'confirmation must be bound to the plan the student saw');
      expect(action.payload['activePlanAtProposal'], equals('plan-A'));
    });

    test('re-proposing the same request reuses the pending action', () async {
      final first = await tool.execute(proposalArgs());
      final second = await tool.execute(proposalArgs());

      expect(pendingRepo.actions, hasLength(1),
          reason: 'a chatty model must not flood the student with duplicates');
      expect(second['pendingActionId'], equals(first['pendingActionId']));
    });

    test('a proposal for a different active plan is queued separately', () async {
      planner.activePlanId = 'plan-A';
      final first = await tool.execute({...proposalArgs(), 'replaceExisting': true});
      planner.activePlanId = 'plan-B';
      final second = await tool.execute({...proposalArgs(), 'replaceExisting': true});

      expect(pendingRepo.actions, hasLength(2));
      expect(second['pendingActionId'], isNot(equals(first['pendingActionId'])));
    });

    test('proposals made in quick succession never share an id', () async {
      for (var days = 1; days <= 20; days++) {
        await tool.execute({...proposalArgs(), 'daysValue': days});
      }

      expect(pendingRepo.actions, hasLength(20));
    });

    test('ignores a caller-supplied confirmationToken', () async {
      final result = await tool.execute({
        ...proposalArgs(),
        'confirmationToken': 'invented-token',
      });

      expect(result['requiresConfirmation'], isTrue);
      expect(result['confirmationToken'], isNull);
      expect(planner.generatePlanCallCount, equals(0),
          reason: 'no token can be consumed by the model');
    });

    test('a model-only loop cannot commit create_plan', () async {
      final registry = ToolRegistry()..register(tool);
      final llm = _ScriptedLlmService([
        'TOOL_CALL: create_plan\n'
            'ARGUMENTS: {"course": "Mathematics", "daysValue": 7, "hoursValue": 2}',
        'TOOL_CALL: create_plan\n'
            'ARGUMENTS: {"course": "Mathematics", "daysValue": 7, "hoursValue": 2, '
            '"confirmationToken": "invented-token"}',
        'TOOL_CALL: create_plan\n'
            'ARGUMENTS: {"course": "Mathematics", "daysValue": 7, "hoursValue": 2, '
            '"confirmationToken": "invented-token-2"}',
        'Your plan is ready.',
      ]);
      final loop = AgentLoop(
        llmService: llm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Plan my Mathematics course for 7 days.',
        studentId: 'student-1',
        systemPrompt: 'You are an academic mentor.',
      );

      expect(response.toolCalls, hasLength(3),
          reason: 'the model iterated and re-called the tool with tokens');
      expect(planner.generatePlanCallCount, equals(0),
          reason: 'without a UI confirmation event nothing may be created');
      expect(planner.activePlanId, isNull);
      expect(pendingRepo.actions, hasLength(1),
          reason: 'the repeated proposals collapsed into one pending action');
    });

    test('refuses to replace an existing active plan without replaceExisting',
        () async {
      planner.activePlanId = 'existing-plan';

      final result = await tool.execute(proposalArgs());

      expect(result['success'], isFalse);
      expect(result['error'], contains('replaceExisting=true'));
      expect(result['existingPlanId'], equals('existing-plan'));
      expect(result['confirmationToken'], isNull);
      expect(pendingRepo.actions, isEmpty,
          reason: 'a plain create must not even propose replacing the plan');
      expect(planner.generatePlanCallCount, equals(0));
      expect(planner.activePlanId, equals('existing-plan'));
    });

    test('fails closed when the active plan cannot be read', () async {
      planner.activePlanIdShouldFail = true;

      final result = await tool.execute(proposalArgs());

      expect(result['success'], isFalse);
      expect(result['error'], contains('active plan read failed'));
      expect(planner.generatePlanCallCount, equals(0));
      expect(pendingRepo.actions, isEmpty);
    });

    test('fails closed when the pending-action store cannot be opened', () async {
      pendingRepo.failOnInit = true;

      final result = await tool.execute(proposalArgs());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull);
      expect(planner.generatePlanCallCount, equals(0));
    });

    test('fails closed when pending actions cannot be read', () async {
      pendingRepo.failOnGetPending = true;

      final result = await tool.execute(proposalArgs());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull);
      expect(planner.generatePlanCallCount, equals(0));
    });

    test('fails closed when the pending action cannot be persisted', () async {
      pendingRepo.failOnCreate = true;

      final result = await tool.execute(proposalArgs());

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull,
          reason: 'no proposal is shown unless it can be confirmed later');
      expect(planner.generatePlanCallCount, equals(0));
    });

    test('parses stringified numeric arguments into the proposal', () async {
      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': '7',
        'hoursValue': '3',
      });

      final proposal = result['proposal'] as Map<String, dynamic>;
      expect(proposal['daysValue'], equals(7));
      expect(proposal['hoursValue'], equals(3));
    });

    test('rejects empty course without touching the planner', () async {
      final result = await tool.execute({'course': '   ', 'daysValue': 7});

      expect(result['success'], isFalse);
      expect(result['error'], contains('course'));
      expect(planner.generatePlanCallCount, equals(0));
      expect(pendingRepo.actions, isEmpty);
    });

    for (final badDays in [0, -3, 366]) {
      test('rejects out-of-range daysValue=$badDays without calling planner',
          () async {
        final result = await tool.execute({
          'course': 'Mathematics',
          'daysValue': badDays,
          'hoursValue': 2,
        });

        expect(result['success'], isFalse);
        expect(result['error'], contains('daysValue'));
        expect(result['error'], contains('365'));
        expect(planner.lastGenerateDaysValue, isNull,
            reason: 'an out-of-range value must never reach the planner');
      });
    }

    for (final badHours in [0, -1, 25]) {
      test('rejects out-of-range hoursValue=$badHours without calling planner',
          () async {
        final result = await tool.execute({
          'course': 'Mathematics',
          'daysValue': 7,
          'hoursValue': badHours,
        });

        expect(result['success'], isFalse);
        expect(result['error'], contains('hoursValue'));
        expect(result['error'], contains('24'));
        expect(planner.lastGenerateHoursValue, isNull,
            reason: 'an out-of-range value must never reach the planner');
      });
    }

    test('accepts boundary daysValue=365 and hoursValue=24', () async {
      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 365,
        'hoursValue': 24,
      });

      expect(result['requiresConfirmation'], isTrue);
      final action = pendingRepo.actions.values.single;
      expect((action.payload['args'] as Map)['daysValue'], equals(365));
      expect((action.payload['args'] as Map)['hoursValue'], equals(24));
    });

    test('reports a validation failure when daysValue is unparseable',
        () async {
      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 'not-a-number',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('daysValue'));
      expect(planner.lastGenerateDaysValue, isNull);
    });
  });
}
