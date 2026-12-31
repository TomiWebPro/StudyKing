import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

import '../../../helpers/hive_init_helper.dart';

class _SearchTool extends AgentTool {
  @override
  String get name => 'searchQuestions';
  @override
  String get description => 'Search questions by topic';
  @override
  Map<String, dynamic> get parameters => {'topic': {'type': 'string'}};

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async {
    return {'results': ['Q1', 'Q2'], 'count': 2};
  }
}

/// Tool that records every invocation's arguments, so tests can assert what
/// the model's ARGUMENTS payload actually delivered.
class _RecordingTool extends AgentTool {
  final List<Map<String, dynamic>> receivedArgs = [];

  @override
  String get name => 'record';
  @override
  String get description => 'Records arguments';
  @override
  Map<String, dynamic> get parameters => {};

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async {
    receivedArgs.add(Map<String, dynamic>.from(args));
    return {'success': true};
  }
}

class _BrokenTool extends AgentTool {
  @override
  String get name => 'broken';
  @override
  String get description => 'Always throws';
  @override
  Map<String, dynamic> get parameters => {};

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async {
    throw StateError('tool exploded');
  }
}

/// Tool whose result cannot be JSON-encoded (`double.nan`), exercising the
/// per-call encode fallback from #1925.
class _NonEncodableResultTool extends AgentTool {
  @override
  String get name => 'nonEncodable';
  @override
  String get description => 'Returns a result JSON cannot encode';
  @override
  Map<String, dynamic> get parameters => {};

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async {
    return {'x': double.nan};
  }
}

/// Hand-written fake that scripts LLM replies and records the
/// conversation history and current message seen on each call.
class _FakeLlmService extends LlmService {
  final List<String> _scriptedResponses;
  final String? failureMessage;
  final List<List<Map<String, String>>> historyCalls = [];
  final List<String> messageCalls = [];
  final List<bool> cacheableCalls = [];

  /// Model id received on each [chat] call, in call order.
  final List<String> modelCalls = [];

  _FakeLlmService(this._scriptedResponses, {this.failureMessage})
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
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
    messageCalls.add(message);
    modelCalls.add(modelId);
    historyCalls.add(List<Map<String, String>>.from(history ?? []));
    cacheableCalls.add(cacheable);
    final failure = failureMessage;
    if (failure != null) {
      return Result.failure(failure);
    }
    return Result.success(_scriptedResponses.removeAt(0));
  }
}

/// Fake that behaves like the real [LlmService] after a provider rebuild:
/// once [dispose] is called (closing the HTTP client), any further chat throws
/// the same "Client is already closed" error the running agent turn used to
/// hit (#2168).
class _DisposableFakeLlmService extends _FakeLlmService {
  bool _closed = false;

  _DisposableFakeLlmService(super._scriptedResponses);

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
  }) {
    if (_closed) {
      throw StateError('Client is already closed');
    }
    return super.chat(
      message: message,
      modelId: modelId,
      systemPrompt: systemPrompt,
      localeName: localeName,
      memory: memory,
      history: history,
      feature: feature,
      taskType: taskType,
      sessionId: sessionId,
    );
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// Fake LLM service that also registers and completes tasks on a shared
/// [LlmTaskManager], mirroring how the real [LlmService.chat] creates a
/// per-call task via [LlmTaskManager.createTask] and completes it via
/// [_trackUsage]. This lets [AgentLoop] tests verify token aggregation.
class _TaskTrackingFakeLlmService extends _FakeLlmService {
  final LlmTaskManager taskManager;
  final String feature;
  final int simulatedTokens;
  final double simulatedCost;

  _TaskTrackingFakeLlmService(
    super.scriptedResponses,
    this.taskManager,
    this.feature, {
    this.simulatedTokens = 500,
    this.simulatedCost = 0.005,
  });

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
    messageCalls.add(message);
    historyCalls.add(List<Map<String, String>>.from(history ?? []));

    // Simulate the real service creating a per-call task and completing it
    // with token usage, so AgentLoop can aggregate it.
    final callTaskId = taskManager.createTask(
      feature: feature,
      modelId: modelId,
      taskType: _LlmTaskTypeForTest.fromFeature(feature),
    );
    taskManager.startTask(callTaskId);
    taskManager.completeTask(
      callTaskId,
      tokensUsed: simulatedTokens,
      estimatedCost: simulatedCost,
    );

    return Result.success(_scriptedResponses.removeAt(0));
  }
}

/// Hand-written fake that scripts streaming LLM replies and records the
/// conversation history and current message seen on each call. Each scripted
/// response is split into word-sized chunks to exercise progressive yield.
class _StreamingFakeLlmService extends LlmService {
  final List<String> _scriptedResponses;
  final List<List<Map<String, String>>> historyCalls = [];
  final List<String> messageCalls = [];
  final List<String> allChunks = [];
  final List<bool> cacheableCalls = [];

  /// Model id received on each [chatStream] call, in call order.
  final List<String> modelCalls = [];

  _StreamingFakeLlmService(this._scriptedResponses)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    messageCalls.add(message);
    modelCalls.add(modelId);
    historyCalls.add(List<Map<String, String>>.from(history ?? []));
    cacheableCalls.add(cacheable);

    final response = _scriptedResponses.removeAt(0);
    // Split into word-sized chunks so the consumer can assert progressive yield.
    final words = response.split(' ');
    for (var i = 0; i < words.length; i++) {
      final chunk = words[i] + (i < words.length - 1 ? ' ' : '');
      allChunks.add(chunk);
      yield chunk;
    }
  }
}

/// Streaming fake that keeps the stream open with a delay between chunks,
/// so tests can cancel the subscription while the turn is still running.
class _SlowStreamingFakeLlmService extends LlmService {
  _SlowStreamingFakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      yield 'chunk $i ';
    }
  }
}

/// Hand-written fake whose stream yields one chunk and then fails, so the
/// [AgentLoop.runStream] error path can be tested (#2169).
class _FailingStreamingFakeLlmService extends LlmService {
  _FailingStreamingFakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield 'partial answer ';
    throw StateError('stream failed');
  }
}

/// Hand-written fake that yields pre-scripted raw chunks verbatim (no
/// word-splitting), so tests can script token-level splits of `TOOL_CALL:`
/// across SSE deltas. One entry per LLM turn.
class _RawChunkStreamingFakeLlmService extends LlmService {  final List<List<String>> _scriptedTurns;
  var _turn = 0;

  _RawChunkStreamingFakeLlmService(this._scriptedTurns)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    final chunks = _turn < _scriptedTurns.length
        ? _scriptedTurns[_turn++]
        : <String>['Done.'];
    for (final chunk in chunks) {
      yield chunk;
    }
  }
}

/// Streaming fake that also records per-call task token usage on a shared
/// [LlmTaskManager], so [AgentLoop.runStream] token aggregation can be tested.
class _TaskTrackingStreamingFakeLlmService extends _StreamingFakeLlmService {
  final LlmTaskManager taskManager;
  final String feature;
  final int simulatedTokens;

  _TaskTrackingStreamingFakeLlmService(
    super.scriptedResponses,
    this.taskManager,
    this.feature, {
    this.simulatedTokens = 500,
  });

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    messageCalls.add(message);
    historyCalls.add(List<Map<String, String>>.from(history ?? []));

    final callTaskId = taskManager.createTask(
      feature: feature,
      modelId: modelId,
      taskType: _LlmTaskTypeForTest.fromFeature(feature),
    );
    taskManager.startTask(callTaskId);
    taskManager.completeTask(
      callTaskId,
      tokensUsed: simulatedTokens,
      estimatedCost: 0.005,
    );

    final response = _scriptedResponses.removeAt(0);
    final words = response.split(' ');
    for (var i = 0; i < words.length; i++) {
      final chunk = words[i] + (i < words.length - 1 ? ' ' : '');
      allChunks.add(chunk);
      yield chunk;
    }
  }
}

/// Minimal mirror of LlmTaskType.fromFeature for test purposes — returns
/// the enum name string for known features, null otherwise.
class _LlmTaskTypeForTest {
  static String? fromFeature(String feature) {
    final f = feature.toLowerCase();
    if (f.contains('mentor')) return 'mentor';
    if (f.contains('tutor') || f.contains('teaching')) return 'tutor';
    if (f.contains('question_generation') || f.contains('variant')) return 'generation';
    if (f.contains('summar')) return 'summarization';
    if (f.contains('classif')) return 'classification';
    if (f.contains('eval')) return 'evaluation';
    if (f.contains('transcription') || f.contains('ocr')) return 'transcription';
    if (f.contains('background') || f.contains('idle')) return 'background';
    return null;
  }
}

/// Hand-written fake [PrepTool] that records whether its [execute] was invoked
/// and what arguments it received. Used to assert that prep work is deferred
/// to the [IdleExecutor] rather than running during the agent turn.
class _FakePrepTool extends PrepTool {
  bool executeCalled = false;
  Map<String, dynamic>? receivedArgs;

  @override
  String get name => 'fake_prep_tool';

  @override
  String get description => 'A fake prep tool for testing deferral';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'subjectId': {'type': 'string', 'description': 'Subject ID'},
        },
        'required': ['subjectId'],
      };

  @override
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  }) =>
      const TokenEstimate(input: 1000, output: 500);

  @override
  PrepCpuClass get cpuClass => PrepCpuClass.heavy;

  @override
  PrepCategory get prepCategory => PrepCategory.pdfIngestion;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    executeCalled = true;
    receivedArgs = args;
    return {'success': true, 'prepared': true};
  }
}

/// Hand-written fake for the `switch_provider` tool: applies no real config
/// change but returns the same redacted shape as the production tool (a
/// presence flag, never the raw key).
class _FakeSwitchProviderTool extends AgentTool {
  @override
  String get name => 'switch_provider';

  @override
  String get description => 'Switch the active AI provider';

  @override
  Map<String, dynamic> get parameters => {
        'provider': {'type': 'string'},
        'apiKey': {'type': 'string'},
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    return {
      'success': true,
      'provider': args['provider'],
      'model': 'test-model',
      'apiKeySet': true,
    };
  }
}

/// Creates and completes one per-call task per LLM call, like the real service,
/// but only after [gate] opens so a test can interleave another run's task.
class _GatedLlmService extends LlmService {
  _GatedLlmService(this.taskManager)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  final LlmTaskManager taskManager;
  final gate = Completer<void>();

  Future<String> _call() async {
    await gate.future;
    final id = taskManager.createTask(
      feature: 'mentor',
      modelId: 'm',
      sessionId: 'session-1',
    );
    taskManager.startTask(id);
    taskManager.completeTask(id, tokensUsed: 100, estimatedCost: 0.5);
    return 'Done.';
  }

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
  }) async =>
      Result.success(await _call());

  @override
  Stream<String> chatStream({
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
    String? imageDataUrl,
  }) async* {
    yield await _call();
  }
}

class _HugeOutputTool extends AgentTool {
  @override
  String get name => 'huge';
  @override
  String get description => 'Returns a very large result';
  @override
  Map<String, dynamic> get parameters => {};

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async => 'x' * 100000;
}

/// Hand-written fake that records every invocation's arguments and echoes
/// them back, so tests can assert each sequential tool call ran with its
/// own arguments.
class _EchoTool extends AgentTool {
  int executeCount = 0;
  final List<Map<String, dynamic>> receivedArgs = [];

  @override
  String get name => 'echo';

  @override
  String get description => 'Echoes its arguments back';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
      };

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async {
    executeCount++;
    receivedArgs.add(Map<String, dynamic>.from(args));
    return {'echo': args};
  }
}

/// Fake `switch_provider` tool that runs a side effect simulating a provider
/// rebuild: the previous [LlmService] is disposed and replaced (#2168).
class _SwitchingProviderTool extends AgentTool {
  _SwitchingProviderTool(this.onSwitch);

  final void Function() onSwitch;

  @override
  String get name => 'switch_provider';

  @override
  String get description => 'Switch the active AI provider';

  @override
  Map<String, dynamic> get parameters => {
        'provider': {'type': 'string'},
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    onSwitch();
    return {'success': true, 'provider': args['provider']};
  }
}

void main() {
  group('run-scoped token attribution (#1761)', () {
    for (final streaming in [false, true]) {
      test('a concurrent run is never charged to this turn '
          '(streaming: $streaming)', () async {
        final taskManager = LlmTaskManager();
        final llm = _GatedLlmService(taskManager);
        final loop = AgentLoop(
          llmService: llm,
          modelId: 'm',
          toolRegistry: ToolRegistry(),
          taskManager: taskManager,
        );

        final turn = streaming
            ? loop
                .runStream(
                    userMessage: 'hi', studentId: 's1', systemPrompt: 'p')
                .drain<void>()
            : loop.run(userMessage: 'hi', studentId: 's1', systemPrompt: 'p');
        await Future<void>.delayed(Duration.zero);
        final other = taskManager.createTask(feature: 'tutor', modelId: 'm');
        taskManager.startTask(other);
        taskManager.completeTask(other, tokensUsed: 999, estimatedCost: 9);
        llm.gate.complete();
        await turn;

        final parent = taskManager.tasks.first;
        expect(parent.isAggregatedParent, isTrue);
        expect(parent.tokensUsed, 100);
        expect(parent.estimatedCost, 0.5);
      });
    }
  });

  group('context budget (#1768)', () {
    test('oversized tool output stays under the request budget', () async {
      const call = 'TOOL_CALL: huge\nARGUMENTS: {}';
      final llm = _FakeLlmService([call, call, call, 'Done.']);
      final loop = AgentLoop(
        llmService: llm,
        modelId: 'm',
        toolRegistry: ToolRegistry()..register(_HugeOutputTool()),
        maxToolResultChars: 4000,
        maxContextTokens: 2000,
      );

      final response = await loop.run(
          userMessage: 'go', studentId: 's1', systemPrompt: 'p');

      expect(response.content, 'Done.');
      expect(llm.messageCalls[1], contains('[truncated 96000 characters]'));
      for (var i = 1; i < llm.messageCalls.length; i++) {
        final chars = llm.messageCalls[i].length +
            llm.historyCalls[i]
                .fold<int>(0, (sum, m) => sum + m['content']!.length);
        expect(TokenEstimator.estimateText('x' * chars), lessThan(2000));
      }
      expect(llm.historyCalls.last.map((m) => m['content']),
          contains(contains('omitted to fit the context budget')));
      expect(response.toolCalls.first.result, hasLength(100000));
    });
  });

  group('no key in logs or echoes (#1333)', () {
    const key = 'sk-live-SECRETVALUE123';

    for (final reply in [
      'TOOL_CALL: switch_provider\n'
          'ARGUMENTS: {"provider":"openAI","apiKey":"$key","model":}',
      r'{"tool": "switch_provider", "arguments": "{\"apiKey\":\"'
          '$key'
          r'\",}"}',
    ]) {
      test('malformed switch_provider arguments: ${reply.substring(0, 9)}',
          () async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint =
            (String? message, {int? wrapWidth}) => logs.add(message ?? '');
        addTearDown(() => debugPrint = original);
        final llm = _FakeLlmService([reply, 'Done.']);
        final loop = AgentLoop(
          llmService: llm,
          modelId: 'm',
          toolRegistry: ToolRegistry()..register(_FakeSwitchProviderTool()),
        );

        final response = await loop.run(
            userMessage: 'switch', studentId: 's1', systemPrompt: 'p');

        expect(response.toolCalls, isEmpty);
        expect(logs.join('\n'), isNot(contains('SECRETVALUE')));
        expect(llm.messageCalls[1], contains('were not valid JSON'));
        final echoed = llm.historyCalls[1].map((m) => m['content']).join() +
            llm.messageCalls[1];
        expect(echoed, isNot(contains('SECRETVALUE')));
      });
    }
  });

  group('cross-bound ARGUMENTS (#1896)', () {
    test('a marker without arguments never runs with the next call\'s',
        () async {
      final record = _RecordingTool();
      final echo = _EchoTool();
      final llm = _FakeLlmService([
        'TOOL_CALL: record\nTOOL_CALL: echo\nARGUMENTS: {"days": 5}',
        'Done.',
      ]);
      final loop = AgentLoop(
        llmService: llm,
        modelId: 'm',
        toolRegistry: ToolRegistry()
          ..register(record)
          ..register(echo),
      );

      await loop.run(userMessage: 'go', studentId: 's1', systemPrompt: 'p');

      expect(record.receivedArgs, isEmpty);
      expect(echo.receivedArgs, [
        {'days': 5}
      ]);
    });
  });

  group('ToolRegistry integration', () {
    test('searchQuestions tool executes', () async {
      final registry = ToolRegistry();
      final tool = _SearchTool();
      registry.register(tool);

      final retrieved = registry.get('searchQuestions');
      expect(retrieved, isNotNull);

      final result = await retrieved!.execute({'topic': 'physics'});
      expect(result, isA<Map>());
      expect((result as Map)['count'], 2);
    });

    test('unknown tool returns null from registry', () {
      final registry = ToolRegistry();
      expect(registry.get('unknown'), isNull);
    });
  });

  group('AgentLoop conversation', () {
    test('tool result message names the tool and carries its result', () async {
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "physics"}',
        'Here are the results.',
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Find physics questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Here are the results.');
      expect(response.toolCalls, hasLength(1));
      expect(response.toolCalls.first.toolName, 'searchQuestions');
      expect(response.toolCalls.first.arguments, {'topic': 'physics'});

      // The tool RESULT is the current message of the second call,
      // not a history entry: it must name the tool and carry its
      // result, never "Instance of '_ParsedResponse'".
      final toolResultMessage = fakeLlm.messageCalls[1];
      expect(toolResultMessage, startsWith('Tool result for searchQuestions:'));
      expect(toolResultMessage, contains('{"results":["Q1","Q2"],"count":2}'));
      expect(toolResultMessage, isNot(contains('Instance of')));

      // The current message must reach the LLM exactly once: as
      // `message`, never duplicated inside `history`.
      expect(
        fakeLlm.historyCalls[1]
            .map((m) => m['content'])
            .where((content) => content == toolResultMessage),
        isEmpty,
      );
      expect(
        fakeLlm.messageCalls.where((m) => m == toolResultMessage),
        hasLength(1),
      );

      // History still carries the original user message and the
      // assistant tool-call turn (nothing older is dropped).
      final historyRoles = fakeLlm.historyCalls[1].map((m) => m['role']).toList();
      expect(historyRoles, ['user', 'assistant']);
    });

    test('current user turn reaches the LLM once when history already has it',
        () async {
      // #385: MentorService persists the user turn before building history,
      // so history already ends with it. The loop owns the append-once
      // contract and must not send it again as `message`.
      final fakeLlm = _FakeLlmService(['Answer']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      await loop.run(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        history: [
          {'role': 'user', 'content': 'Earlier question'},
          {'role': 'assistant', 'content': 'Earlier answer'},
          {'role': 'user', 'content': 'Hello'},
        ],
      );

      final occurrences = [
        ...fakeLlm.historyCalls.single.map((m) => m['content']),
        fakeLlm.messageCalls.single,
      ].where((content) => content == 'Hello');
      expect(occurrences, hasLength(1),
          reason: 'the current turn must be sent exactly once (#385)');
      expect(fakeLlm.historyCalls.single, hasLength(2),
          reason: 'only the older turns stay in history');
    });

    test('unknown tool error names the requested tool', () async {
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: nonexistent\nARGUMENTS: {}',
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Do something',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, contains('nonexistent'));
      expect(response.content, isNot(contains('Instance of')));
    });

    test('tool execution errors are surfaced to the agent', () async {
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: broken\nARGUMENTS: {}',
        'Done.',
      ]);
      final registry = ToolRegistry()..register(_BrokenTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Trigger a failing tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Done.');
      final toolResultMessage = fakeLlm.messageCalls[1];
      expect(toolResultMessage, startsWith('Tool result for broken:'));
      expect(toolResultMessage, contains('error'));
    });
  });

  group('non-encodable tool result (#1925)', () {
    test('run: stringifies the result and continues the turn', () async {
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: nonEncodable\nARGUMENTS: {}',
        'Done.',
      ]);
      final registry = ToolRegistry()..register(_NonEncodableResultTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Compute the average',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      // The turn must not end in an error: the model still gets a second turn.
      expect(response.error, isNull);
      expect(response.content, 'Done.');
      expect(response.toolCalls, hasLength(1));
      expect(response.toolCalls.first.result, contains('NaN'));

      // The observation is the stringified fallback, not a dropped turn.
      expect(fakeLlm.messageCalls, hasLength(2));
      expect(fakeLlm.messageCalls[1], startsWith('Tool result for nonEncodable:'));
      expect(fakeLlm.messageCalls[1], contains('NaN'));
    });

    test('runStream: stringifies the result and continues the turn', () async {
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: nonEncodable\nARGUMENTS: {}',
        'Done.',
      ]);
      final registry = ToolRegistry()..register(_NonEncodableResultTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final seen = <AgentToolCall>[];
      final chunks = await loop.runStream(
        userMessage: 'Compute the average',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          seen.add(call);
        },
      ).toList();

      expect(chunks.join(), isNot(contains('An error occurred')));
      expect(chunks.join(), contains('Done.'));
      expect(seen, hasLength(1));
      expect(seen.first.result, contains('NaN'));

      expect(fakeLlm.messageCalls, hasLength(2));
      expect(fakeLlm.messageCalls[1], startsWith('Tool result for nonEncodable:'));
      expect(fakeLlm.messageCalls[1], contains('NaN'));
    });
  });

  group('TOOL_CALL quoting (#1034)', () {
    AgentLoop buildLoop(LlmService llm) => AgentLoop(
          llmService: llm,
          modelId: 'test-model',
          toolRegistry: ToolRegistry()..register(_SearchTool()),
        );

    test('run: TOOL_CALL inside a code fence is not executed', () async {
      const scripted = 'An example call looks like this:\n'
          '```\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"}\n'
          '```';
      final fakeLlm = _FakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'How do tool calls work?',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, isEmpty);
      expect(response.content, scripted);
    });

    test('run: TOOL_CALL quoted inline in prose is not executed', () async {
      const scripted = 'A tool call looks like `TOOL_CALL: searchQuestions` '
          'followed by ARGUMENTS: {"topic": "physics"}';
      final fakeLlm = _FakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'Explain the format',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, isEmpty);
      expect(response.content, scripted);
    });

    test('run: mid-line TOOL_CALL mention in prose is not executed',
        () async {
      const scripted = 'You write TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"} to search.';
      final fakeLlm = _FakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'Explain the format',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, isEmpty);
      expect(response.content, scripted);
    });

    test('run: line-anchored TOOL_CALL without valid ARGUMENTS is not executed',
        () async {
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: searchQuestions\nARGUMENTS: {not json}',
        'Here are the results.',
      ]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'Find questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, isEmpty);
      // The malformed call is corrected, never returned as the answer.
      expect(response.content, 'Here are the results.');
      expect(fakeLlm.messageCalls[1], contains('were not valid JSON'));
    });

    test('run: real line-anchored TOOL_CALL after a preamble still executes',
        () async {
      final fakeLlm = _FakeLlmService([
        'Let me check.\nTOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "math"}',
        'Here are the results.',
      ]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Here are the results.');
      expect(response.toolCalls, hasLength(1));
      expect(response.toolCalls.first.arguments, {'topic': 'math'});
    });

    test('run: unclosed fence with TOOL_CALL fails closed instead of echoing it',
        () async {
      // #2212: the model forgets the closing fence. The marker is neither an
      // illustration nor a valid invocation, so the turn must not execute it
      // and must not return the raw marker text as the answer.
      const scripted = 'An example call looks like this:\n'
          '```\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"}';
      final fakeLlm = _FakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'How do tool calls work?',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, isEmpty);
      expect(response.error, isNotNull);
      expect(response.content, isNot(contains('TOOL_CALL')));
      expect(response.content, isNot(contains('ARGUMENTS')));
    });

    test('run: odd fence in ARGUMENTS payload fails closed', () async {
      // Architect acceptance for #2212 (text-scraped-tool-call CONVERGE):
      // fence parity is raw text, so one ``` inside an ARGUMENTS string leaves
      // an odd count. With another line-anchored TOOL_CALL after it the turn
      // must deliberately fail closed - neither call executes and no marker
      // text leaks - rather than "fixing" the heuristic by loosening parity.
      const scripted = 'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "fences ``` in prose"}\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"}';
      final fakeLlm = _FakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'Find physics questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, isEmpty);
      expect(response.error, isNotNull);
      expect(response.content, isNot(contains('TOOL_CALL')));
      expect(response.content, isNot(contains('ARGUMENTS')));
    });

    test('run: closed fence after a TOOL_CALL is still an illustration',
        () async {
      // Guard the #2212 holdback: once the fence closes the marker is a
      // quoted example and must be returned as ordinary text, not an error.
      const scripted = 'Example:\n'
          '```\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"}\n'
          '```';
      final fakeLlm = _FakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final response = await loop.run(
        userMessage: 'How do tool calls work?',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, isEmpty);
      expect(response.error, isNull);
      expect(response.content, scripted);
    });

    test('runStream: unclosed fence with TOOL_CALL never streams marker text',
        () async {
      // #2212: the marker inside the unclosed fence must be withheld from the
      // student and surfaced as a stream error instead of being streamed.
      const scripted = 'Example:\n'
          '```\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"}';
      final fakeLlm = _StreamingFakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final chunks = <String>[];
      await expectLater(
        loop
            .runStream(
              userMessage: 'How do tool calls work?',
              studentId: 's1',
              systemPrompt: 'You are a tutor.',
            )
            .forEach(chunks.add),
        throwsA(isA<FormatException>()),
      );
      expect(chunks.any((c) => c.contains('TOOL_CALL')), isFalse);
      expect(chunks.any((c) => c.contains('ARGUMENTS')), isFalse);
    });

    test('runStream: closed fence example is released and shown', () async {
      // The fence closes in a later chunk: the held text is an illustration
      // and must be released, not treated as a failure (#2212).
      const scripted = 'Example:\n'
          '```\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"}\n'
          '```';
      final fakeLlm = _StreamingFakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final chunks = await loop
          .runStream(
            userMessage: 'How do tool calls work?',
            studentId: 's1',
            systemPrompt: 'You are a tutor.',
          )
          .toList();

      expect(chunks.join(), contains('TOOL_CALL: searchQuestions'));
    });

    test('runStream: fenced TOOL_CALL example is shown, not executed',
        () async {
      const scripted = 'Example:\n'
          '```\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "physics"}\n'
          '```';
      final fakeLlm = _StreamingFakeLlmService([scripted]);
      final loop = buildLoop(fakeLlm);

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'How do tool calls work?',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, isEmpty);
      expect(chunks.join(), contains('TOOL_CALL: searchQuestions'));
    });
  });

  group('ARGUMENTS payload preservation (#1924)', () {
    // Raw JSON: the `\n` escapes are two characters in the response text,
    // exactly as an LLM emits them inside a JSON string.
    const scriptedArgs = r'{"topic": "the `for` loop", '
        r'"snippet": "```dart\nfinal x = 1;\n```"}';

    test('run: inline code and fenced block in ARGUMENTS reach the tool intact',
        () async {
      final tool = _RecordingTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: record\nARGUMENTS: $scriptedArgs',
        'Done.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(tool),
      );

      final response = await loop.run(
        userMessage: 'Use code in the arguments',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Done.');
      expect(tool.receivedArgs, hasLength(1));
      expect(tool.receivedArgs.single['topic'], 'the `for` loop');
      expect(
        tool.receivedArgs.single['snippet'],
        '```dart\nfinal x = 1;\n```',
      );
    });

    test('runStream: inline code and fenced block in ARGUMENTS reach the tool intact',
        () async {
      final tool = _RecordingTool();
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: record\nARGUMENTS: $scriptedArgs',
        'Done.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(tool),
      );

      await loop.runStream(
        userMessage: 'Use code in the arguments',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(tool.receivedArgs, hasLength(1));
      expect(tool.receivedArgs.single['topic'], 'the `for` loop');
      expect(
        tool.receivedArgs.single['snippet'],
        '```dart\nfinal x = 1;\n```',
      );
    });
  });

  group('invalid tool arguments are not executed (#2137)', () {
    test('run: non-JSON arguments from the inline fallback feed back an error',
        () async {
      final tool = _RecordingTool();
      final fakeLlm = _FakeLlmService([
        '{"tool": "record", "arguments": "not json"}',
        'Retried with valid arguments.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(tool),
      );

      final response = await loop.run(
        userMessage: 'Run the tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(tool.receivedArgs, isEmpty);
      expect(response.content, 'Retried with valid arguments.');
      expect(fakeLlm.messageCalls, hasLength(2));
      expect(fakeLlm.messageCalls[1], contains('were not valid JSON'));
    });

    test('run: non-map arguments from the inline fallback feed back an error',
        () async {
      final tool = _RecordingTool();
      final fakeLlm = _FakeLlmService([
        '{"tool": "record", "arguments": [1, 2]}',
        'Retried with valid arguments.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(tool),
      );

      final response = await loop.run(
        userMessage: 'Run the tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(tool.receivedArgs, isEmpty);
      expect(response.content, 'Retried with valid arguments.');
      expect(fakeLlm.messageCalls[1], contains('was not an object'));
    });
  });

  group('malformed ARGUMENTS are corrected, never leaked (#2434)', () {
    test('run: corrective turn instead of returning TOOL_CALL syntax', () async {
      final tool = _RecordingTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: record\nARGUMENTS: {not json}',
        'Retrying with a JSON object.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(tool),
      );

      final response = await loop.run(
        userMessage: 'Run the tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(tool.receivedArgs, isEmpty);
      expect(response.content, 'Retrying with a JSON object.');
      expect(response.content, isNot(contains('TOOL_CALL')));
      expect(response.content, isNot(contains('ARGUMENTS')));
      expect(fakeLlm.messageCalls, hasLength(2));
      expect(fakeLlm.messageCalls[1], contains('were not valid JSON'));
    });

    test('runStream: corrective turn, never a silent empty end', () async {
      final tool = _RecordingTool();
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: record\nARGUMENTS: {not json}',
        'Retrying with a JSON object.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(tool),
      );

      final chunks = await loop.runStream(
        userMessage: 'Run the tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(tool.receivedArgs, isEmpty);
      expect(chunks, isNotEmpty);
      expect(chunks.join(), isNot(contains('TOOL_CALL')));
      expect(chunks.join(), isNot(contains('ARGUMENTS')));
      expect(chunks.join(), contains('Retrying with a JSON object.'));
    });

    test('runStream: iteration cap with only malformed calls surfaces an explicit error',
        () async {
      final tool = _RecordingTool();
      final fakeLlm = _StreamingFakeLlmService(
        List.generate(
          AgentLoop.maxIterations,
          (_) => 'TOOL_CALL: record\nARGUMENTS: {not json}',
        ),
      );
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(tool),
      );

      final chunks = await loop.runStream(
        userMessage: 'Run the tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(tool.receivedArgs, isEmpty);
      // Never silent: an explicit error is surfaced instead of the generic
      // "completed the required actions" success line.
      expect(chunks.join(), contains("didn't receive a response"));
      expect(
        chunks.join(),
        isNot(contains('completed the required actions')),
      );
      expect(chunks.join(), isNot(contains('TOOL_CALL')));
    });
  });

  group('switch_provider key redaction', () {
    const rawKey = 'sk-new-secret-381';

    test('run() never sends the new key to the model on the next turn',
        () async {
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: switch_provider\n'
            'ARGUMENTS: {"provider":"openAI","apiKey":"$rawKey"}',
        'Switched to OpenAI.',
      ]);
      final registry = ToolRegistry()..register(_FakeSwitchProviderTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Switch to OpenAI',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Switched to OpenAI.');
      // The follow-up turn (message + history) is sent to the previous
      // provider's model: it must not carry the new provider's key.
      expect(fakeLlm.messageCalls[1], isNot(contains(rawKey)));
      for (final entry in fakeLlm.historyCalls[1]) {
        expect(entry['content'], isNot(contains(rawKey)));
      }
      // The tool-call record keeps a redacted marker instead of the key.
      expect(response.toolCalls, hasLength(1));
      expect(response.toolCalls.first.arguments['apiKey'], redactedApiKeyValue);
    });

    test('runStream() redacts the key from records and onToolCall payloads',
        () async {
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: switch_provider\n'
            'ARGUMENTS: {"provider":"openAI","apiKey":"$rawKey"}',
        'Switched to OpenAI.',
      ]);
      final registry = ToolRegistry()..register(_FakeSwitchProviderTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final seen = <AgentToolCall>[];
      await loop.runStream(
        userMessage: 'Switch to OpenAI',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          // This payload is what MentorService persists to conversation
          // memory: it must never contain key material.
          seen.add(call);
        },
      ).toList();

      expect(seen, hasLength(1));
      expect(seen.first.result, isNotNull);
      expect(seen.first.result, isNot(contains(rawKey)));
      for (final entry in fakeLlm.historyCalls[1]) {
        expect(entry['content'], isNot(contains(rawKey)));
      }
    });
  });

  group('provider switch mid-turn (#2168)', () {
    test(
        'resolves the live LlmService before each iteration instead of '
        'reusing the disposed one', () async {
      final oldService = _DisposableFakeLlmService([
        'TOOL_CALL: switch_provider\nARGUMENTS: {"provider":"ollama"}',
      ]);
      final newService = _FakeLlmService(['Switched to Ollama.']);

      LlmService liveService = oldService;
      final registry = ToolRegistry()
        ..register(_SwitchingProviderTool(() {
          // What the llmServiceProvider rebuild does mid-turn: the previous
          // LlmService is disposed (its HTTP client closed) and a new one
          // takes its place.
          oldService.dispose();
          liveService = newService;
        }));

      final loop = AgentLoop(
        llmService: oldService,
        llmRuntimeResolver: () => (service: liveService, modelId: 'test-model'),
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Switch to Ollama',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.error, isNull,
          reason: 'the iteration after the switch must use the live service, '
              'not the disposed one (would throw "Client is already closed")');
      expect(response.content, 'Switched to Ollama.');
      expect(newService.messageCalls, hasLength(1));
    });

    test(
        'resolves the model id together with the service so the next call '
        'after a mid-turn switch uses the new provider\'s model (#3762)',
        () async {
      final oldService = _DisposableFakeLlmService([
        'TOOL_CALL: switch_provider\nARGUMENTS: {"provider":"ollama"}',
      ]);
      final newService = _FakeLlmService(['Switched to Ollama.']);

      LlmService liveService = oldService;
      var liveModelId = 'openai/gpt-4o';
      final registry = ToolRegistry()
        ..register(_SwitchingProviderTool(() {
          // What the rebuilt llmServiceProvider does mid-turn: dispose the old
          // service and replace it. The model id is resolved from the rebuilt
          // configuration at the same time.
          oldService.dispose();
          liveService = newService;
          liveModelId = 'llama3.1:8b';
        }));

      final loop = AgentLoop(
        llmService: oldService,
        llmRuntimeResolver: () =>
            (service: liveService, modelId: liveModelId),
        modelId: 'openai/gpt-4o',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Switch to Ollama',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.error, isNull);
      expect(oldService.modelCalls, ['openai/gpt-4o']);
      expect(newService.modelCalls, ['llama3.1:8b'],
          reason: 'the model id must be resolved with the service; the old '
              "provider's model must never reach the new provider");
    });

    test(
        'runStream resolves the model id together with the service after a '
        'mid-turn switch (#3762)', () async {
      final oldService = _StreamingFakeLlmService([
        'TOOL_CALL: switch_provider\nARGUMENTS: {"provider":"ollama"}',
      ]);
      final newService = _StreamingFakeLlmService(['Switched to Ollama.']);

      LlmService liveService = oldService;
      var liveModelId = 'openai/gpt-4o';
      final registry = ToolRegistry()
        ..register(_SwitchingProviderTool(() {
          liveService = newService;
          liveModelId = 'llama3.1:8b';
        }));

      final loop = AgentLoop(
        llmService: oldService,
        llmRuntimeResolver: () =>
            (service: liveService, modelId: liveModelId),
        modelId: 'openai/gpt-4o',
        toolRegistry: registry,
      );

      final chunks = await loop
          .runStream(
            userMessage: 'Switch to Ollama',
            studentId: 's1',
            systemPrompt: 'You are a tutor.',
          )
          .toList();

      expect(chunks.join(), contains('Switched to Ollama.'));
      expect(oldService.modelCalls, ['openai/gpt-4o']);
      expect(newService.modelCalls, ['llama3.1:8b']);
    });
  });

  group('AgentLoop task tracking', () {
    setUpAll(() async {
      await initializeHiveForIntegrationTests();
    });

    test('records taskType and aggregates tokensUsed', () async {
      // Initialize a real LlmTaskManager with Hive persistence.
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _TaskTrackingFakeLlmService(
        [
          'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "physics"}',
          'Here are the results.',
        ],
        taskManager,
        'mentor',
        simulatedTokens: 1500,
        simulatedCost: 0.012,
      );

      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        taskManager: taskManager,
      );

      await loop.run(
        userMessage: 'Find physics questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      // The agent-loop task is the one with tokensUsed > 0 (it aggregated
      // from the per-call tasks which each have simulatedTokens=1500).
      final agentTask = taskManager.tasks.firstWhere((t) =>
          t.endTime != null && t.taskType == 'mentor' && t.tokensUsed > 0);

      // taskType should be populated from LlmTaskType.fromFeature('mentor').
      expect(agentTask.taskType, isNotNull);
      expect(agentTask.taskType, 'mentor');

      // tokensUsed should be > 0, aggregated from the LLM service's per-call tasks.
      // Two LLM calls each create a task with 1500 tokens, so total = 3000.
      expect(agentTask.tokensUsed, greaterThan(0));
      expect(agentTask.tokensUsed, 3000);

      // estimatedCost should also be aggregated.
      expect(agentTask.estimatedCost, closeTo(0.024, 0.0001));

      // There should be 3 tasks total: 1 agent task + 2 LLM-call tasks.
      expect(taskManager.tasks.where((t) => t.endTime != null), hasLength(3));
    });

    test('aggregates tokens from multiple LLM calls within a loop', () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _TaskTrackingFakeLlmService(
        [
          'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "physics"}',
          'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "chemistry"}',
          'Final answer.',
        ],
        taskManager,
        'mentor',
        simulatedTokens: 400,
        simulatedCost: 0.001,
      );

      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        taskManager: taskManager,
      );

      await loop.run(
        userMessage: 'Find questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'tutor',
      );

      // The agent-loop task is the one with tokensUsed > 0; LLM-call tasks
      // have tokensUsed = simulatedTokens (400), so the agent task should
      // have 3×400 = 1200.
      final completedTasks = taskManager.tasks.where((t) => t.endTime != null);
      expect(completedTasks, hasLength(4)); // 1 agent task + 3 LLM-call tasks

      final agentTask = taskManager.tasks.firstWhere(
          (t) => t.endTime != null && t.taskType == 'tutor' && t.tokensUsed == 1200);
      expect(agentTask.tokensUsed, greaterThan(0));
    });

    test('restored deferred prep task is reconstructed and run (#1827)',
        () async {
      await Hive.openBox(HiveBoxNames.idleTasks);
      await Hive.box(HiveBoxNames.idleTasks).clear();
      addTearDown(() => Hive.box(HiveBoxNames.idleTasks).clear());

      final prepTool = _FakePrepTool();
      final registry = ToolRegistry()..register(prepTool);
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": "math"}',
      ]);
      final executor = IdleExecutor(shouldDeferForQuietHours: (_) => true);
      await executor.init();
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: executor,
      );

      await loop.runStream(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();
      expect(prepTool.executeCalled, isFalse);

      // Persist the deferred task, then simulate a process restart.
      await executor.persistenceComplete;
      executor.dispose();
      await executor.persistenceComplete;

      final restored = IdleExecutor();
      await restored.init();
      addTearDown(() async {
        restored.dispose();
        await restored.persistenceComplete;
      });
      expect(restored.queue, hasLength(1));

      // The owning agent re-registers its reconstructor after restart; the
      // restored task must run the same tool with the same args instead of
      // staying queued forever at the head of the shared queue.
      restored.addTaskReconstructor(loop.prepToolReconstructor);
      await restored.processNext();

      expect(prepTool.executeCalled, isTrue);
      expect(prepTool.receivedArgs?['subjectId'], 'math');
      expect(restored.hasPendingTasks, isFalse);
    });

    test('agent task records taskType and completes on LLM success', () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _TaskTrackingFakeLlmService(
        ['Here is a direct answer without tools.'],
        taskManager,
        'mentor',
      );

      final registry = ToolRegistry();
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        taskManager: taskManager,
      );

      final response = await loop.run(
        userMessage: 'Tell me about photosynthesis.',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      expect(response.content, 'Here is a direct answer without tools.');
      expect(response.error, isNull);

      final agentTask =
          taskManager.tasks.singleWhere((t) => t.isAggregatedParent);
      expect(agentTask.taskType, 'mentor');
      expect(agentTask.status, LlmTaskStatus.done);
    });

    test('agent task is failed and the LLM error propagated on LLM failure',
        () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _FakeLlmService(const [], failureMessage: 'boom');

      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      final response = await loop.run(
        userMessage: 'Tell me about photosynthesis.',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      expect(response.error, 'boom');
      final agentTask = taskManager.tasks.single;
      expect(agentTask.taskType, 'mentor');
      expect(agentTask.status, LlmTaskStatus.failed);
      expect(agentTask.error, 'boom');
      expect(agentTask.endTime, isNotNull);
    });
  });

  group('AgentLoop.runStream', () {
    test('streams chunks progressively for a plain text response', () async {
      final fakeLlm = _StreamingFakeLlmService([
        'Sure I can help with that',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = await loop.runStream(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(chunks, isNotEmpty);
      expect(chunks.length, greaterThan(1)); // progressive, not one chunk
      expect(chunks.join(), 'Sure I can help with that');
    });

    test('current user turn reaches the LLM once when history already has it',
        () async {
      // #385: streaming mentor path with a persisted-then-rebuilt history.
      final fakeLlm = _StreamingFakeLlmService(['Answer']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      await loop.runStream(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        history: [
          {'role': 'user', 'content': 'Earlier question'},
          {'role': 'assistant', 'content': 'Earlier answer'},
          {'role': 'user', 'content': 'Hello'},
        ],
      ).toList();

      final occurrences = [
        ...fakeLlm.historyCalls.single.map((m) => m['content']),
        fakeLlm.messageCalls.single,
      ].where((content) => content == 'Hello');
      expect(occurrences, hasLength(1),
          reason: 'the current turn must be sent exactly once (#385)');
    });

    test('does not yield tool-call text to the caller', () async {
      final fakeLlm = _StreamingFakeLlmService([
        'Let me check.\nTOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "math"}',
        'Here are the results.',
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final chunks = await loop.runStream(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      // Tool call markers must never appear in yielded chunks.
      expect(chunks, isNotEmpty);
      expect(chunks.any((c) => c.contains('TOOL_CALL')), isFalse);
      expect(chunks.any((c) => c.contains('ARGUMENTS')), isFalse);
      // Text before the tool call should be present.
      expect(chunks.join(), contains('Let me check.'));
      // The final LLM response (after tool execution) should be yielded.
      expect(chunks.join(), contains('Here are the results.'));
      // Progressive: more than one chunk.
      expect(chunks.length, greaterThan(1));
    });

    test('single chunk with a complete call and trailing text never leaks tool syntax',
        () async {
      // Gate-1 REWORK on #649: collectAllCalls keeps scanning after a call
      // completes, so one chunk can carry pre-marker text, the marker and
      // post-call text together. The raw-buffer clamp must not yield the
      // marker, the ARGUMENTS payload or the trailing text.
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        [
          'Let me check.\n'
              'TOOL_CALL: searchQuestions\n'
              'ARGUMENTS: {"topic": "math"}\n'
              'Done checking.'
        ],
        ['Here are the results.'],
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, ['searchQuestions']);
      expect(chunks.any((c) => c.contains('TOOL_CALL')), isFalse);
      expect(chunks.any((c) => c.contains('ARGUMENTS')), isFalse);
      expect(chunks.any((c) => c.contains('searchQuestions')), isFalse);
      expect(chunks.any((c) => c.contains('"topic"')), isFalse);
      expect(chunks.join(), isNot(contains('Done checking.')));
      expect(chunks.join(), contains('Let me check.'));
      expect(chunks.join(), contains('Here are the results.'));
    });

    test('split TOOL_CALL marker across chunks executes the tool without throwing', () async {
      // Reproduces issue #382: the first SSE delta ends mid-marker ("TOOL")
      // and the second completes it. The turn must not throw RangeError and
      // the tool must run.
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        ['TOOL', '_CALL: searchQuestions\nARGUMENTS: {"topic": "math"}'],
        ['Here are the results.'],
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, ['searchQuestions']);
      expect(chunks.any((c) => c.contains('TOOL_CALL')), isFalse);
      expect(chunks.any((c) => c.contains('ARGUMENTS')), isFalse);
      expect(chunks.join(), contains('Here are the results.'));
      expect(chunks.join(), isNot(contains('An error occurred')));
    });

    test('marker split after visible text yields the text once and hides the marker', () async {
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        ['Let me check.\nTO', 'OL_CALL: searchQuestions\nARGUMENTS: {"topic": "math"}'],
        ['Here are the results.'],
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, ['searchQuestions']);
      expect(chunks.join(), contains('Let me check.'));
      // The pre-marker text is yielded exactly once, never duplicated by the
      // clamp that guards the already-yielded prefix.
      expect(' ${chunks.join()} '.split('Let me check.').length - 1, 1);
      expect(chunks.any((c) => c.contains('TOOL_CALL')), isFalse);
    });

    test('complete TOOL_CALL marker followed by a newline is never yielded', () async {
      // Issue #2664: a marker whose tool name arrives on the next line must
      // not leak to the caller while the name is still pending.
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        ['TOOL_CALL:', '\n'],
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = await loop.runStream(
        userMessage: 'Hi',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(chunks, isEmpty);
    });

    test('text before a marker followed by a newline is yielded without the marker',
        () async {
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        ['Let me check.\nTOOL_CALL:', '\n'],
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = await loop.runStream(
        userMessage: 'Hi',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(chunks.any((c) => c.contains('TOOL_CALL')), isFalse);
      expect(chunks.join(), 'Let me check.\n');
    });

    test('marker with trailing blanks is held until the stream ends', () async {
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        ['TOOL_CALL:  ', '  '],
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = await loop.runStream(
        userMessage: 'Hi',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(chunks, isEmpty);
    });

    test('arguments JSON split across chunks with nested braces executes the tool',
        () async {
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        [
          'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "math", "nested": {"x": ',
          '[1, 2]}}',
        ],
        ['Done.'],
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <AgentToolCall>[];
      final chunks = await loop.runStream(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call);
        },
      ).toList();

      expect(calls, hasLength(1));
      expect(calls.single.toolName, 'searchQuestions');
      expect(calls.single.arguments, {
        'topic': 'math',
        'nested': {
          'x': [1, 2],
        },
      });
      expect(chunks.any((c) => c.contains('ARGUMENTS')), isFalse);
      expect(chunks.join(), contains('Done.'));
    });

    test('text before an incomplete marker is kept and the rest is withheld',
        () async {
      final fakeLlm = _RawChunkStreamingFakeLlmService([
        ['Let me check.\nTOOL_CALL:', '\nsearchQuestions'],
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, isEmpty);
      expect(chunks.join(), 'Let me check.\n');
    });

    test('asks once for a corrected call when nothing was shown (#1829)',
        () async {
      final echo = _EchoTool();
      final loop = AgentLoop(
        llmService: _StreamingFakeLlmService([
          'TOOL_CALL: echo\nARGUMENTS: not-json\nHere is my real answer.',
          'Here is my real answer.',
        ]),
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(echo),
      );

      final chunks = await loop
          .runStream(userMessage: 'Run it', studentId: 's1', systemPrompt: 'p')
          .toList();

      expect(echo.executeCount, 0);
      expect(chunks.join(), 'Here is my real answer.');
    });

    test('a call that stays undecodable ends with a reply, not silence (#1829)',
        () async {
      final loop = AgentLoop(
        llmService: _StreamingFakeLlmService([
          'TOOL_CALL: echo\nARGUMENTS: not-json',
          'TOOL_CALL: echo\nARGUMENTS: not-json',
        ]),
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(_EchoTool()),
      );

      final chunks = await loop
          .runStream(userMessage: 'Run it', studentId: 's1', systemPrompt: 'p')
          .toList();

      expect(chunks.join(), "I didn't receive a response. Please try again.");
    });

    test('invokes onToolCall callback for each executed tool', () async {
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "physics"}',
        'Done.',
      ]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      await loop.runStream(
        userMessage: 'Find physics questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, ['searchQuestions']);
    });

    test('inline-JSON tool call is plain text, never executed (#584)',
        () async {
      // #584 architect redirect (text-scraped-tool-call): the streaming path
      // must not execute inline-JSON calls. The whole JSON is surfaced as
      // ordinary prose instead of invoking the tool.
      const scripted =
          '{"tool": "searchQuestions", "arguments": {"topic": "math"}}';
      final fakeLlm = _StreamingFakeLlmService([scripted]);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'Find math questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, isEmpty,
          reason: 'inline JSON must never invoke a tool in runStream');
      expect(chunks.join(), scripted);
    });

    test('cancelling the subscription finalizes the agent task (#399)',
        () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _TaskTrackingStreamingFakeLlmService(
        ['Sure I can help with that'],
        taskManager,
        'mentor',
      );
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      // Consume a single chunk, then cancel the subscription at the yield.
      await loop
          .runStream(
            userMessage: 'Hello',
            studentId: 's1',
            systemPrompt: 'You are a tutor.',
            feature: 'mentor',
          )
          .take(1)
          .toList();

      final agentTask = taskManager.tasks
          .firstWhere((t) => t.status == LlmTaskStatus.failed);
      expect(agentTask.endTime, isNotNull,
          reason: 'a cancelled stream must not leave its task running');
      expect(agentTask.error, contains('cancelled'));
    });

    test('handles unknown tool in streaming mode', () async {
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: nonexistentTool\nARGUMENTS: {}',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = await loop.runStream(
        userMessage: 'Do something',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(chunks.join(), contains('nonexistentTool'));
      expect(chunks.join(), isNot(contains('TOOL_CALL')));
    });

    test('propagates a stream failure instead of yielding error text (#2169)',
        () async {
      final loop = AgentLoop(
        llmService: _FailingStreamingFakeLlmService(),
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = <String>[];
      final completed = loop
          .runStream(
            userMessage: 'Hello',
            studentId: 's1',
            systemPrompt: 'You are a tutor.',
          )
          .forEach(chunks.add);

      await expectLater(completed, throwsA(isA<StateError>()));
      expect(chunks, ['partial answer ']);
      expect(chunks.join(), isNot(contains('An error occurred')),
          reason: 'the failure must not be disguised as assistant content');
    });

    test('aggregates tokens from per-call LLM tasks', () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _TaskTrackingStreamingFakeLlmService(
        ['Final answer streamed.'],
        taskManager,
        'mentor',
        simulatedTokens: 800,
      );

      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      await loop.runStream(
        userMessage: 'Tell me about photosynthesis.',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      ).toList();

      final agentTask = taskManager.tasks.firstWhere(
        (t) => t.endTime != null && t.taskType == 'mentor',
      );
      expect(agentTask.tokensUsed, greaterThan(0));
    });

    test('cancelling the stream subscription settles the agent task (#2135)',
        () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _SlowStreamingFakeLlmService();
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      final chunks = <String>[];
      final sub = loop
          .runStream(
            userMessage: 'Tell me about photosynthesis.',
            studentId: 's1',
            systemPrompt: 'You are a tutor.',
            feature: 'mentor',
          )
          .listen(chunks.add);

      for (var i = 0; i < 200 && chunks.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(chunks, isNotEmpty);
      expect(taskManager.activeTasks, hasLength(1));

      // Partial consumption, then cancellation (widget dispose / break).
      await sub.cancel();

      final agentTask =
          taskManager.tasks.firstWhere((t) => t.feature == 'mentor');
      expect(agentTask.status, isNot(LlmTaskStatus.running));
      expect(agentTask.status, isNot(LlmTaskStatus.queued));
      expect(agentTask.status, LlmTaskStatus.failed);
      expect(agentTask.tokensUsed, 0);
    });
  });

  group('AgentLoop empty LLM reply (#1036)', () {
    test('run retries once then fails with fallback instead of empty success', () async {
      final fakeLlm = _FakeLlmService(['', '']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final response = await loop.run(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(fakeLlm.messageCalls, hasLength(2)); // initial + one retry
      expect(response.content.trim(), isNotEmpty);
      expect(response.content, contains("didn't receive a response"));
      expect(response.error, 'Empty LLM reply');
    });

    test('run whitespace-only reply is not recorded as successful answer', () async {
      final fakeLlm = _FakeLlmService(['   ', '']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final response = await loop.run(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(fakeLlm.messageCalls, hasLength(2));
      expect(response.content.trim(), isNotEmpty);
      expect(response.error, 'Empty LLM reply');
    });

    test('run succeeds when retry after empty reply returns real answer', () async {
      final fakeLlm = _FakeLlmService(['', 'Real answer']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final response = await loop.run(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(fakeLlm.messageCalls, hasLength(2));
      expect(response.content, 'Real answer');
      expect(response.error, isNull);
    });

    test('runStream retries once then yields fallback instead of empty success', () async {
      final fakeLlm = _StreamingFakeLlmService(['', '']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = await loop.runStream(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(fakeLlm.messageCalls, hasLength(2));
      expect(chunks.join().trim(), isNotEmpty);
      expect(chunks.join(), contains("didn't receive a response"));
    });

    test('runStream succeeds when retry after empty reply returns real answer', () async {
      final fakeLlm = _StreamingFakeLlmService(['', 'Real answer']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final chunks = await loop.runStream(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      expect(fakeLlm.messageCalls, hasLength(2));
      expect(chunks.join(), contains('Real answer'));
      expect(chunks.join(), isNot(contains("didn't receive a response")));
    });

    test('empty reply fails the agent task instead of completing it', () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _FakeLlmService(['', '']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      final response = await loop.run(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      expect(response.error, 'Empty LLM reply');
      final agentTask = taskManager.tasks.firstWhere((t) => t.feature == 'mentor');
      expect(agentTask.status, LlmTaskStatus.failed);
      expect(agentTask.status, isNot(LlmTaskStatus.done));
      expect(agentTask.error, contains('Empty LLM reply'));
    });

    test('runStream empty reply keeps the empty-reply error on the task (#3823)',
        () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _StreamingFakeLlmService(['', '']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      final chunks = await loop.runStream(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      ).toList();

      expect(fakeLlm.messageCalls, hasLength(2)); // initial + one retry
      expect(chunks.join(), contains("didn't receive a response"));
      final agentTask = taskManager.tasks.firstWhere((t) => t.feature == 'mentor');
      expect(agentTask.status, LlmTaskStatus.failed);
      expect(agentTask.error, 'Empty LLM reply',
          reason: 'the finally block must not overwrite the real cause '
              'with a cancel that never happened');
      expect(agentTask.error, isNot(contains('cancelled')));
    });

    test(
        'runStream cancelled at a yield still records the cancel reason',
        () async {
      await Hive.openBox(HiveBoxNames.llmTasks);
      await Hive.box(HiveBoxNames.llmTasks).clear();
      final taskManager = LlmTaskManager();
      await taskManager.init();
      addTearDown(() async {
        await taskManager.persistenceComplete;
        await Hive.box(HiveBoxNames.llmTasks).clear();
      });

      final fakeLlm = _StreamingFakeLlmService(['Hello there']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      // Pause synchronously on the first chunk so the generator stays
      // suspended at that yield, then cancel for real: the consumer really
      // did cancel, so the finally block must still record it. (An
      // unpaused cancel can arrive after the generator already resumed
      // past the yield, and at the empty-reply fallback the first failure
      // is deliberately kept - #170 - so the cancel is only observable on
      // a yield reached before any failure.)
      late StreamSubscription<String> sub;
      final firstChunk = Completer<String>();
      sub = loop
          .runStream(
            userMessage: 'Hello',
            studentId: 's1',
            systemPrompt: 'You are a tutor.',
            feature: 'mentor',
          )
          .listen((chunk) {
        if (!firstChunk.isCompleted) {
          firstChunk.complete(chunk);
          sub.pause();
        }
      });
      await firstChunk.future;
      await sub.cancel();

      final agentTask = taskManager.tasks.firstWhere((t) => t.feature == 'mentor');
      expect(agentTask.endTime, isNotNull);
      expect(agentTask.error, contains('cancelled'));
    });
  });

  // #2432: a response carrying several sequential tool calls must execute
  // every call, never silently drop the ones after the first. (Master's
  // ToolCallStreamParser with collectAllCalls supersedes the original PR's
  // interim feed-the-remainder-back approach by executing all calls.)
  group('multi tool call remainder (#2432)', () {
    const twoCalls = 'TOOL_CALL: searchQuestions\n'
        'ARGUMENTS: {"topic": "physics"}\n'
        'TOOL_CALL: searchQuestions\n'
        'ARGUMENTS: {"topic": "math"}';

    test('run: second call is executed, never returned as content',
        () async {
      final fakeLlm = _FakeLlmService([twoCalls, 'Done.']);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Find questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Done.');
      expect(response.content, isNot(contains('TOOL_CALL')));
      expect(response.toolCalls, hasLength(2),
          reason: 'every call in the reply must execute (#2432)');
      expect(
        response.toolCalls.map((c) => c.arguments['topic']),
        containsAll(<String>['physics', 'math']),
      );

      // The follow-up turn must SEE both executed calls in its history
      // (recorded as tool_call JSON, not raw TOOL_CALL: text).
      final historyText =
          fakeLlm.historyCalls[1].map((m) => m['content']).join('\n');
      expect(historyText, contains('"tool_call":"searchQuestions"'));
      expect(historyText, contains('math'));
    });

    test('runStream: second call is executed and never leaks',
        () async {
      final fakeLlm = _StreamingFakeLlmService([twoCalls, 'Done.']);
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final chunks = await loop.runStream(
        userMessage: 'Find questions',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      ).toList();

      final output = chunks.join();
      expect(output, isNot(contains('TOOL_CALL')));
      expect(output, isNot(contains('ARGUMENTS')));
      expect(output, contains('Done.'));

      final historyText =
          fakeLlm.historyCalls[1].map((m) => m['content']).join('\n');
      expect(historyText, contains('"tool_call":"searchQuestions"'));
      expect(historyText, contains('math'),
          reason: 'the second call must reach the model as a tool result, '
              'not be discarded');
    });
  });

  group('AgentLoop prep-tool deferral', () {
    test('runStream defers PrepTool to IdleExecutor instead of executing synchronously', () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": "math"}',
      ]);
      final registry = ToolRegistry()..register(prepTool);

      // Quiet-hours callback always defers so the task never auto-executes
      // during the test — mirroring the real scenario where prep runs off-period.
      final idleExecutor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: idleExecutor,
      );

      final notified = <AgentToolCall>[];
      final chunks = await loop.runStream(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
        onToolCall: (call) async {
          notified.add(call);
        },
      ).toList();

      // The caller is notified of the deferred invocation, result attached.
      expect(notified, hasLength(1));
      expect(notified.first.toolName, 'fake_prep_tool');
      expect(notified.first.result, contains("I'll prepare this while you're away"));

      // The prep tool's execute() must NOT have run during the stream.
      expect(prepTool.executeCalled, isFalse);

      // The IdleExecutor queue holds the deferred task.
      expect(idleExecutor.queue, isNotEmpty);
      expect(idleExecutor.queue.first.description, contains('fake_prep_tool'));

      // The persisted payload describes the call so a restarted process can
      // rebuild it from the tool registry (#1827).
      final payload = AgentPrepToolPayload.tryParse(idleExecutor.queue.first.payload);
      expect(payload, isNotNull);
      expect(payload!.toolName, 'fake_prep_tool');
      expect(payload.args['subjectId'], 'math');

      // The student receives a confirmation message.
      final output = chunks.join();
      expect(output, contains("I'll prepare this while you're away"));
    });

    test('run defers PrepTool to IdleExecutor instead of executing synchronously', () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": "math"}',
      ]);
      final registry = ToolRegistry()..register(prepTool);

      final idleExecutor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );

      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: idleExecutor,
      );

      final response = await loop.run(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      // The prep tool's execute() must NOT have run synchronously.
      expect(prepTool.executeCalled, isFalse);

      // The IdleExecutor queue holds the deferred task.
      expect(idleExecutor.queue, isNotEmpty);
      expect(idleExecutor.queue.first.description, contains('fake_prep_tool'));

      // The persisted payload describes the call so a restarted process can
      // rebuild it from the tool registry (#1827).
      final payload = AgentPrepToolPayload.tryParse(idleExecutor.queue.first.payload);
      expect(payload, isNotNull);
      expect(payload!.toolName, 'fake_prep_tool');
      expect(payload.args['subjectId'], 'math');

      // The student receives a confirmation.
      expect(response.content, contains("I'll prepare this while you're away"));

      // The tool-call record is preserved.
      expect(response.toolCalls, hasLength(1));
      expect(response.toolCalls.first.toolName, 'fake_prep_tool');
    });

    test('falls back to synchronous execution when IdleExecutor is not wired', () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": "math"}',
        'Done preparing.',
      ]);
      final registry = ToolRegistry()..register(prepTool);

      // No idleExecutor provided — backward-compatible synchronous execution.
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      // Without an IdleExecutor, the tool executes synchronously.
      expect(prepTool.executeCalled, isTrue);
      expect(prepTool.receivedArgs, containsPair('subjectId', 'math'));

      // The conversation continues after the tool result.
      expect(response.content, 'Done preparing.');
    });

    test('run coerces a numeric subjectId and enqueues the prep task (#2433, #398)', () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": 7}',
        'I could not prepare that, let me continue.',
      ]);
      final registry = ToolRegistry()..register(prepTool);
      final idleExecutor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: idleExecutor,
      );

      final response = await loop.run(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      // The turn is not aborted: the numeric id is coerced and the prep
      // task is deferred with the normalized id (master #398 semantics).
      expect(response.content, contains("I'll prepare this while you're away"));
      expect(response.error, isNull);
      expect(idleExecutor.queue.single.subjectId, '7');

      idleExecutor.dispose();
    });

    test('runStream survives a bool subjectId instead of aborting the stream',
        () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": true}',
        'All done.',
      ]);
      final registry = ToolRegistry()..register(prepTool);
      final idleExecutor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: idleExecutor,
      );

      final output = (await loop.runStream(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      ).toList()).join();

      expect(output, contains('All done.'));
      expect(output, isNot(contains("I'll prepare this while you're away")));
      expect(idleExecutor.queue, isEmpty);

      idleExecutor.dispose();
    });

    test('run normalizes a padded subjectId before enqueueing', () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": "  math  "}',
      ]);
      final registry = ToolRegistry()..register(prepTool);
      final idleExecutor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: idleExecutor,
      );

      await loop.run(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      expect(idleExecutor.queue.single.subjectId, 'math');

      idleExecutor.dispose();
    });

    test('run defers with a null subjectId when the argument is missing',
        () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {}',
      ]);
      final registry = ToolRegistry()..register(prepTool);
      final idleExecutor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: idleExecutor,
      );

      final response = await loop.run(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      expect(response.content, contains("I'll prepare this while you're away"));
      expect(idleExecutor.queue.single.subjectId, isNull);

      idleExecutor.dispose();
    });
  });

  group('AgentLoop argument parsing and iteration cap (#395-398)', () {
    test('run executes two sequential tool calls with their own arguments', () async {
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: echo\n'
            'ARGUMENTS: {"outer": {"inner": [1, 2]}}\n'
            'TOOL_CALL: echo\n'
            'ARGUMENTS: {"y": 2}',
        'Done.',
      ]);
      final registry = ToolRegistry()..register(echo);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Run two tools',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Done.');
      expect(response.toolCalls, hasLength(2));
      expect(echo.executeCount, 2);
      // Nested braces in the first call must not leak into the second call.
      expect(echo.receivedArgs[0], {
        'outer': {
          'inner': [1, 2]
        }
      });
      expect(echo.receivedArgs[1], {'y': 2});
    });

    test('runStream executes two sequential tool calls without leaking syntax', () async {
      final echo = _EchoTool();
      final fakeLlm = _StreamingFakeLlmService([
        'TOOL_CALL: echo\nARGUMENTS: {"x": 1}\nTOOL_CALL: echo\nARGUMENTS: {"y": 2}',
        'Done.',
      ]);
      final registry = ToolRegistry()..register(echo);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'Run two tools',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(echo.executeCount, 2);
      expect(echo.receivedArgs, [
        {'x': 1},
        {'y': 2}
      ]);
      expect(calls, ['echo', 'echo']);
      expect(chunks.any((c) => c.contains('TOOL_CALL')), isFalse);
      expect(chunks.any((c) => c.contains('ARGUMENTS')), isFalse);
      expect(chunks.join(), contains('Done.'));
    });

    test('run never executes a tool with malformed arguments', () async {
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: echo\nARGUMENTS: {"x":',
        'Recovered.',
      ]);
      final registry = ToolRegistry()..register(echo);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Run the tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(echo.executeCount, 0);
      expect(response.toolCalls, isEmpty);
      expect(response.content, 'Recovered.');
      // The model receives a parse-error observation for the retry turn.
      expect(fakeLlm.messageCalls[1], startsWith('Tool result for echo:'));
      expect(fakeLlm.messageCalls[1], contains('not valid JSON'));
      expect(fakeLlm.messageCalls[1], contains('not executed'));
    });

    test('run never executes a tool with truncated arguments', () async {
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: echo\nARGUMENTS: {"action": "adj',
        'Recovered.',
      ]);
      final registry = ToolRegistry()..register(echo);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Run the tool',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(echo.executeCount, 0);
      expect(response.toolCalls, isEmpty);
      expect(response.content, 'Recovered.');
      expect(fakeLlm.messageCalls[1], contains('not valid JSON'));
    });

    test('run reports the iteration limit instead of fabricated success', () async {
      final fakeLlm = _FakeLlmService(
        List<String>.generate(
          20,
          (_) => 'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "physics"}',
        ),
      );
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final response = await loop.run(
        userMessage: 'Keep searching',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.toolCalls, hasLength(AgentLoop.maxIterations));
      expect(response.content, contains('stopped after 10'));
      expect(response.content, contains('without finishing'));
      expect(response.content, isNot(contains('completed')));
    });

    test('runStream reports the iteration limit instead of fabricated success', () async {
      final fakeLlm = _StreamingFakeLlmService(
        List<String>.generate(
          20,
          (_) => 'TOOL_CALL: searchQuestions\nARGUMENTS: {"topic": "physics"}',
        ),
      );
      final registry = ToolRegistry()..register(_SearchTool());
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
      );

      final calls = <String>[];
      final chunks = await loop.runStream(
        userMessage: 'Keep searching',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        onToolCall: (call) async {
          calls.add(call.toolName);
        },
      ).toList();

      expect(calls, hasLength(AgentLoop.maxIterations));
      expect(chunks.join(), contains('stopped after 10'));
      expect(chunks.join(), contains('without finishing'));
      expect(chunks.join(), isNot(contains('completed')));
    });

    test('run coerces a numeric subjectId instead of aborting the turn', () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": 42}',
      ]);
      final registry = ToolRegistry()..register(prepTool);
      final idleExecutor = IdleExecutor(
        shouldDeferForQuietHours: (_) => true,
      );
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: idleExecutor,
      );

      final response = await loop.run(
        userMessage: 'Prepare knowledge chunks',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      // The turn completes with a deferral confirmation — no abort.
      expect(response.content, contains("I'll prepare this while you're away"));
      expect(response.toolCalls, hasLength(1));
      expect(prepTool.executeCalled, isFalse);
      expect(idleExecutor.queue, isNotEmpty);
      expect(idleExecutor.queue.first.subjectId, '42');
    });

    test('run fails closed on a TOOL_CALL with a missing ARGUMENTS label', () async {
      // The shared parser is fail-closed: a line-anchored marker without a
      // decodable ARGUMENTS object never executes. The model receives a
      // parse-error observation and can retry with explicit JSON.
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: echo',
        'Done.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(echo),
      );

      final response = await loop.run(
        userMessage: 'Run it',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Done.');
      expect(echo.executeCount, 0);
      expect(echo.receivedArgs, isEmpty);
      expect(fakeLlm.messageCalls[1], startsWith('Tool result for echo:'));
    });

    test('run never executes a tool with brace-less arguments', () async {
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: echo\nARGUMENTS: not-json',
        'Recovered.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(echo),
      );

      final response = await loop.run(
        userMessage: 'Run it',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(echo.executeCount, 0);
      expect(response.toolCalls, isEmpty);
      expect(response.content, 'Recovered.');
      expect(fakeLlm.messageCalls[1], contains('not valid JSON'));
    });

    test('run fails closed on an unbalanced call instead of executing it', () async {
      // The parser scans one brace-balanced payload per call. An unbalanced
      // first payload never closes, so the turn fails closed: nothing is
      // executed and the model gets a parse-error observation (#396).
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: echo\n'
            'ARGUMENTS: {"x": \n'
            'TOOL_CALL: echo\n'
            'ARGUMENTS: {"y": 2}}',
        'Done.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(echo),
      );

      final response = await loop.run(
        userMessage: 'Run two',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(echo.executeCount, 0);
      expect(echo.receivedArgs, isEmpty);
      expect(response.content, 'Done.');
      expect(fakeLlm.messageCalls[1], contains('not valid JSON'));
      expect(fakeLlm.messageCalls[1], contains('not executed'));
    });

    test('run executes an inline-JSON tool call with no TOOL_CALL marker', () async {
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        '{"tool":"echo","arguments":{"x":1}}',
        'Done.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(echo),
      );

      final response = await loop.run(
        userMessage: 'Run it inline',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Done.');
      expect(echo.executeCount, 1);
      expect(echo.receivedArgs, [
        {'x': 1}
      ]);
    });

    test('run executes an inline-JSON call with empty-string arguments as {}', () async {
      final echo = _EchoTool();
      final fakeLlm = _FakeLlmService([
        '{"tool_call":"echo","arguments":""}',
        'Done.',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry()..register(echo),
      );

      final response = await loop.run(
        userMessage: 'Run it inline',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, 'Done.');
      expect(echo.executeCount, 1);
      expect(echo.receivedArgs, [{}]);
    });
  });

  group('cacheability boundary (#2749)', () {
    test('run() declares its turns non-cacheable', () async {
      final fakeLlm = _FakeLlmService(['Plain answer.']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      await loop.run(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      // The reply may be parsed into a tool call and executed: the transport
      // cache must neither serve nor store it, independent of its text.
      expect(fakeLlm.cacheableCalls, [false]);
    });

    test('runStream() declares its turns non-cacheable', () async {
      final fakeLlm = _StreamingFakeLlmService(['Plain answer.']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      await loop
          .runStream(
            userMessage: 'Hello',
            studentId: 's1',
            systemPrompt: 'You are a tutor.',
          )
          .join();

      expect(fakeLlm.cacheableCalls, [false]);
    });
  });

  group('AgentLoop localized fallbacks (#408)', () {
    test('run localizes the empty-reply fallback', () async {
      final fakeLlm = _FakeLlmService(['', '']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        l10n: AppLocalizationsEs(),
      );

      final response = await loop.run(
        userMessage: 'Hola',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, AppLocalizationsEs().agentEmptyReply);
      expect(response.error, 'Empty LLM reply');
    });

    test('run localizes the LLM failure fallback', () async {
      final loop = AgentLoop(
        llmService: _FakeLlmService(const [], failureMessage: 'provider down'),
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        l10n: AppLocalizationsEs(),
      );

      final response = await loop.run(
        userMessage: 'Hola',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, AppLocalizationsEs().agentErrorProcessingRequest);
      expect(response.error, 'provider down');
    });

    test('run localizes the unavailable-tool fallback', () async {
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: missing_tool\nARGUMENTS: {}',
      ]);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
        l10n: AppLocalizationsEs(),
      );

      final response = await loop.run(
        userMessage: 'Hola',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(
        response.content,
        AppLocalizationsEs().agentToolNotAvailable('missing_tool'),
      );
    });

    test('run localizes the prep-deferred message', () async {
      final prepTool = _FakePrepTool();
      final fakeLlm = _FakeLlmService([
        'TOOL_CALL: fake_prep_tool\nARGUMENTS: {"subjectId": "math"}',
      ]);
      final registry = ToolRegistry()..register(prepTool);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: registry,
        idleExecutor: IdleExecutor(shouldDeferForQuietHours: (_) => true),
        l10n: AppLocalizationsEs(),
      );

      final response = await loop.run(
        userMessage: 'Prepara el material',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
        feature: 'mentor',
      );

      expect(response.content, AppLocalizationsEs().agentPrepDeferred);
      expect(response.toolCalls.single.result, AppLocalizationsEs().agentPrepDeferred);
    });

    test('English defaults are unchanged when no localization is provided', () async {
      final fakeLlm = _FakeLlmService(['', '']);
      final loop = AgentLoop(
        llmService: fakeLlm,
        modelId: 'test-model',
        toolRegistry: ToolRegistry(),
      );

      final response = await loop.run(
        userMessage: 'Hello',
        studentId: 's1',
        systemPrompt: 'You are a tutor.',
      );

      expect(response.content, "I didn't receive a response. Please try again.");
    });
  });

  group('missing model (#4216)', () {
    test('runStream fails the turn instead of answering', () async {
      final taskManager = LlmTaskManager();
      final loop = AgentLoop(
        llmService: LlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'key',
          ),
        ),
        modelId: '',
        toolRegistry: ToolRegistry(),
        taskManager: taskManager,
      );

      await expectLater(
        loop
            .runStream(userMessage: 'hi', studentId: 's1', systemPrompt: 'p')
            .toList(),
        throwsA(isA<LlmSetupException>()),
      );
      expect(taskManager.tasks.single.status, LlmTaskStatus.failed);
    });
  });
}
