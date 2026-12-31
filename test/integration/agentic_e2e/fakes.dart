/// Fake LLM service and test tools for agentic e2e integration tests.
///
/// These fakes exercise the real [AgentLoop] parser
/// (TOOL_CALL: / ARGUMENTS:) without hitting the network.
/// Every fake LLM response is deterministic — no API keys required.
///
/// File placement: `test/integration/agentic_e2e/` (integration-level,
/// separate from unit and widget tests per AGENTS.md).
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/llm_agent_providers.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';

/// Scripts deterministic [AgentLoop]-compatible responses.
///
/// Each entry in `_script` corresponds to one `chat()` call.
/// Responses may contain `TOOL_CALL:` / `ARGUMENTS:` directives that
/// the real parser in [AgentLoop._parseResponse] will consume.
///
/// When the script is exhausted the service returns the last scripted
/// value, so multi-turn loops that exceed expectations degrade
/// deterministically rather than throwing.
class FakeAgentLlmService extends LlmService {
  final List<String> _script;
  final List<String> chatMessages = [];
  final List<String> chatModels = [];
  final List<String> chatFeatures = [];

  FakeAgentLlmService(
    List<String> script, {
    super.taskManager,
    super.usageMeter,
  })  : _script = List<String>.of(script),
        super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'fake-key-for-agentic-e2e',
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
    chatMessages.add(message);
    chatModels.add(modelId);
    chatFeatures.add(feature);

    final response = _script.isNotEmpty
        ? _script.removeAt(0)
        : (chatMessages.isNotEmpty ? chatMessages.last : '');
    return Result.success(response);
  }

  /// Returns the number of `chat()` calls remaining in the script.
  int get remainingResponses => _script.length;
}

/// Streaming counterpart to [FakeAgentLlmService] — overrides
/// `chatStream` to emit deterministic `Stream<String>` chunks instead of
/// hitting the network.
///
/// Each entry in `_chunkScript` is the **full list of chunks** for one
/// `chatStream()` call. This lets tests simulate:
///   - a single chunk containing the entire response,
///   - a complete `TOOL_CALL:` + `ARGUMENTS:` split across multiple chunks
///     (partial-marker detection),
///   - text followed by a tool call, etc.
///
/// When the script is exhausted, the service yields the last received
/// message — so multi-turn loops that exceed expectations degrade
/// deterministically rather than throwing.
class FakeStreamingLlmService extends LlmService {
  final List<List<String>> _chunkScript;
  final List<String> chatMessages = [];
  final List<String> chatModels = [];
  final List<String> chatFeatures = [];

  FakeStreamingLlmService(
    List<List<String>> chunkScript, {
    super.taskManager,
    super.usageMeter,
  })  : _chunkScript = chunkScript.map((e) => List<String>.of(e)).toList(),
        super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'fake-key-for-agentic-e2e',
            model: 'test-model',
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
    chatMessages.add(message);
    chatModels.add(modelId);
    chatFeatures.add(feature);

    final chunks = _chunkScript.isNotEmpty
        ? _chunkScript.removeAt(0)
        : (chatMessages.isNotEmpty ? [chatMessages.last] : <String>[]);

    for (final chunk in chunks) {
      yield chunk;
    }
  }

  /// Returns the number of `chatStream()` responses remaining in the script.
  int get remainingResponses => _chunkScript.length;
}

/// A test [AgentTool] that records every invocation.
///
/// Use [returns] to configure the map returned by [execute].
/// Use [throwOnCall] to make the tool fail on a specific 1-based call index.
class RecordingTool extends AgentTool {
  final String _name;
  final String _description;
  final Map<String, dynamic> _parameters;
  final Map<String, dynamic> returns;
  final int? throwOnCall;
  int callCount = 0;
  final List<Map<String, dynamic>> receivedArgs = [];

  RecordingTool({
    String name = 'record',
    String description = 'A recording test tool',
    Map<String, dynamic>? parameters,
    this.returns = const {'success': true, 'result': 'ok'},
    this.throwOnCall,
  })  : _name = name,
        _description = description,
        _parameters = parameters ??
            {'type': 'object', 'properties': {}, 'required': []};

  @override
  String get name => _name;

  @override
  String get description => _description;

  @override
  Map<String, dynamic> get parameters => _parameters;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    callCount++;
    receivedArgs.add(Map<String, dynamic>.from(args));

    if (throwOnCall != null && callCount == throwOnCall) {
      throw StateError('RecordingTool forced failure on call $callCount');
    }

    // Clone to avoid external mutation.
    return Map<String, dynamic>.from(returns);
  }
}

/// Tool names `llmAgentToolsProvider` registers, read from the provider
/// itself so the audits follow the real registry (#4097).
final Set<String> registeredToolNames = () {
  final container = ProviderContainer();
  final names =
      container.read(llmAgentToolsProvider).map((tool) => tool.name).toSet();
  container.dispose();
  return names;
}();

/// The tools the app is meant to offer. The audit compares this with
/// [registeredToolNames], so removing or adding a registration fails it and
/// names the tool.
const Set<String> expectedToolNames = {
  // Interactive mentor tools
  'explain_differently',
  'suggest_practice',
  'schedule_lesson',
  'reschedule_lesson',
  'cancel_lesson',
  'schedule_rest_day',
  'wellbeing_adjust_schedule',
  'remember_student_fact',
  'switch_syllabus_focus',
  'switch_provider',
  'create_plan',
  'modify_plan',
  'add_subject_to_plan',
  'search_questions',
  'get_student_stats',
  'get_weak_topics',
  'get_adherence_trends',
  'get_lesson_history',
  'create_practice_session',
  'review_mistakes',
  'get_syllabus_structure',
  'generate_lesson_blocks',
  // Off-period preparation toolbox (Vision Next-Term §4.3)
  'ingest_pdf_to_kb',
  'enqueue_question_variants',
  'pre_generate_lesson',
  'refresh_mastery',
  // Source-content grounding tools (Vision Next-Term §3.1)
  'read_source_content',
  'search_sources',
  'revisit_sources',
  // Vision Next-Term §24: reconstruct described charts/diagrams into Mermaid specs
  'reconstruct_chart',
  'get_daily_plan',
  'update_roadmap',
};

/// Fake [LlmService] that always returns a failure from [chat].
///
/// Used to test transcript persistence when the AgentLoop encounters a
/// network/API error — the transcript must still be written to disk
/// with the `error` field populated.
class FailingAgentLlmService extends LlmService {
  final String errorMessage;
  final List<String> chatMessages = [];

  FailingAgentLlmService(this.errorMessage)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'fake-key-for-agentic-e2e',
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
    chatMessages.add(message);
    return Result.failure(errorMessage);
  }
}

/// A tool that always throws, regardless of arguments.
class AlwaysThrowTool extends AgentTool {
  @override
  String get name => 'always_throw';

  @override
  String get description => 'Always throws an exception';

  @override
  Map<String, dynamic> get parameters =>
      {'type': 'object', 'properties': {}, 'required': []};

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    throw StateError('always_throw simulated failure');
  }
}

/// Captures a single AgentLoop run for assertion — the tool calls made,
/// the final assistant content, and whether an error was surfaced.
class AgentRunCapture {
  final List<AgentToolCall> toolCalls;
  final String content;
  final String? error;

  AgentRunCapture({
    required this.toolCalls,
    required this.content,
    this.error,
  });

  /// Names of all tools invoked during the run, in order.
  List<String> get toolNames => toolCalls.map((t) => t.toolName).toList();

  /// True if [toolName] was invoked.
  bool wasCalled(String toolName) => toolNames.contains(toolName);

  /// Serialised JSON of the arguments passed to the first invocation of [toolName].
  Map<String, dynamic>? argsFor(String toolName) {
    final call = toolCalls.firstWhere(
      (t) => t.toolName == toolName,
      orElse: () => throw StateError('Tool not called: $toolName'),
    );
    return call.arguments;
  }

  /// The result string returned to the LLM for the first invocation of [toolName].
  String? resultFor(String toolName) {
    final call = toolCalls.firstWhere(
      (t) => t.toolName == toolName,
      orElse: () => throw StateError('Tool not called: $toolName'),
    );
    return call.result;
  }

  /// Human-readable trace suitable for dry-run scenario output.
  String toTrace() {
    final buffer = StringBuffer();
    buffer.writeln('CHECK: TRACE');
    buffer.writeln('  Content: $content');
    buffer.writeln('  Error: ${error ?? 'none'}');
    for (final tc in toolCalls) {
      buffer.writeln('  TOOL_CALL: ${tc.toolName}');
      buffer.writeln('    arguments: ${jsonEncode(tc.arguments)}');
      buffer.writeln('    result: ${tc.result ?? "null"}');
    }
    buffer.writeln('CHECK: PASS');
    return buffer.toString();
  }

  /// Audit of tools that were *needed* vs *had* in the registry.
  static String auditTools({
    required List<String> needed,
    required Set<String> available,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('TOOL_CONTEXT_AUDIT:');
    for (final tool in needed) {
      final had = available.contains(tool);
      buffer.writeln('  - NEEDS: $tool -> ${had ? "HAD" : "MISSING"}');
    }
    final missing = needed.where((t) => !available.contains(t)).toList();
    if (missing.isEmpty) {
      buffer.writeln('  RESULT: all needed tools available');
    } else {
      buffer.writeln(
        '  RESULT: ${missing.length} tool(s) missing: ${missing.join(", ")}',
      );
    }
    return buffer.toString();
  }
}
