import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';

class AgentLoop {
  static final Logger _logger = const Logger('AgentLoop');

  /// Maximum think→act→observe iterations before the loop stops.
  /// Exposed for offline integration tests that script tool-call loops.
  @visibleForTesting
  static const int maxIterations = 10;
  static const int _maxIterations = maxIterations;

  final LlmService _llmService;
  final String _modelId;
  final ToolRegistry _toolRegistry;
  final LlmTaskManager? _taskManager;

  /// Optional [IdleExecutor] used to defer [PrepTool] invocations to off-period
  /// execution (Vision Next-Term §4.1–§4.2). When non-null, any tool resolved
  /// from the registry that is a [PrepTool] is enqueued here instead of
  /// executed synchronously, so live mentor/teaching conversations never stall
  /// on prep LLM calls. When null (e.g. legacy tests), prep tools fall back to
  /// synchronous execution for backward compatibility.
  final IdleExecutor? _idleExecutor;

  AgentLoop({
    required LlmService llmService,
    required String modelId,
    required ToolRegistry toolRegistry,
    LlmTaskManager? taskManager,
    IdleExecutor? idleExecutor,
  })  : _llmService = llmService,
        _modelId = modelId,
        _toolRegistry = toolRegistry,
        _taskManager = taskManager,
        _idleExecutor = idleExecutor;

  /// Read-only access to the tool registry, exposed for tests that need
  /// to assert on the set of registered tools (e.g. dry-run scenario audits).
  ToolRegistry get toolRegistry => _toolRegistry;

  Future<AgentResponse> run({
    required String userMessage,
    required String studentId,
    required String systemPrompt,
    String feature = 'agent',
    List<Map<String, String>>? history,
    String? sessionId,
  }) async {
    final taskType = LlmTaskType.fromFeature(feature)?.name;
    final taskId = _taskManager?.createTask(
      feature: feature,
      modelId: _modelId,
      taskType: taskType,
      sessionId: sessionId,
    ) ?? '';
    _taskManager?.startTask(taskId);

    // Snapshot task IDs that already existed before this run so we can
    // aggregate token counts from the LLM service's per-call tasks after
    // the loop finishes (they share the same [LlmTaskManager]).
    final preRunTaskIds = _taskManager != null
        ? Set<String>.from(_taskManager.tasks.map((t) => t.id))
        : const <String>{};

    final messages = <Map<String, String>>[];
    messages.add({'role': 'system', 'content': _buildAgentSystemPrompt(systemPrompt)});
    if (history != null) {
      messages.addAll(history);
    }
    messages.add({'role': 'user', 'content': userMessage});

    final toolCalls = <AgentToolCall>[];
    var finalContent = '';
    var iteration = 0;
    var emptyReplyRetried = false;
    var emptyReplyPendingRetry = false;
    var emptyReplyExhausted = false;

    try {
      while (iteration < _maxIterations) {
        iteration++;
        final result = await _llmService.chat(
          message: messages.last['content']!,
          modelId: _modelId,
          systemPrompt: _buildAgentSystemPrompt(systemPrompt),
          // The last message is passed as `message` above; chat appends it
          // after the history entries, so it must NOT also appear in history
          // or the LLM would receive it twice. Index 0 is the agent system
          // prompt, which chat also takes separately as `systemPrompt`.
          history: messages.sublist(1, messages.length - 1),
          feature: feature,
          sessionId: sessionId,
        );

        if (result.isFailure) {
          _taskManager?.failTask(taskId, result.error!);
          return AgentResponse(
            content: 'I encountered an error processing your request.',
            toolCalls: toolCalls,
            error: result.error,
          );
        }

        final response = result.data!;
        final parsed = _parseResponse(response);

        if (parsed == null || parsed.toolName.isEmpty) {
          if (response.trim().isEmpty) {
            // An empty/whitespace-only reply is a failed turn, not a
            // successful empty answer (#1036): retry once, then fail
            // below instead of completing the task with empty content.
            if (!emptyReplyRetried) {
              emptyReplyRetried = true;
              emptyReplyPendingRetry = true;
              _logger.w('LLM returned an empty reply; retrying once');
              continue;
            }
            emptyReplyExhausted = true;
            finalContent = '';
            break;
          }
          emptyReplyPendingRetry = false;
          finalContent = response;
          break;
        }

        emptyReplyPendingRetry = false;
        final tool = _toolRegistry.get(parsed.toolName);
        if (tool == null) {
          finalContent = 'I tried to use a tool "${parsed.toolName}" but it is not available.';
          break;
        }

        Map<String, dynamic> toolArgs = {};
        try {
          toolArgs = parsed.toolArguments.isNotEmpty
              ? jsonDecode(parsed.toolArguments) as Map<String, dynamic>
              : {};
        } catch (e) {
          _logger.w('Failed to parse tool arguments JSON: $e');
          toolArgs = {};
        }

        final toolCallId = const Uuid().v4();
        toolCalls.add(AgentToolCall(
          id: toolCallId,
          toolName: parsed.toolName,
          arguments: toolArgs,
        ));

        // Vision Next-Term §4.1–§4.2: PrepTools (PDF ingestion, question
        // variant generation, lesson pre-generation, mastery refresh) are
        // off-period work. When an IdleExecutor is wired, defer them so live
        // conversations never stall on prep LLM calls — the work executes during
        // idle/away time, not during the live turn.
        if (tool is PrepTool && _idleExecutor != null) {
          await _deferPrepTool(
            tool,
            toolArgs,
            parsed.toolName,
          );
          finalContent = _prepDeferredMessage;
          toolCalls.last.result = _prepDeferredMessage;
          break;
        }

        dynamic toolResult;
        try {
          toolResult = await tool.execute(toolArgs);
        } catch (e) {
          _logger.w('Tool execution failed: $e');
          toolResult = {'error': e.toString()};
        }

        var resultStr = toolResult is String ? toolResult : jsonEncode(toolResult);
        var recordArguments = parsed.toolArguments;
        if (parsed.toolName == 'switch_provider') {
          // The new provider's key travels in this tool's arguments. It must
          // reach the secure credential store via the tool callback, but it
          // must never be echoed to the (previous) provider's model in the
          // follow-up turn, so redact it from every recorded copy.
          resultStr = redactApiKeyValues(resultStr);
          recordArguments = redactApiKeyValues(recordArguments);
          redactApiKeyInArgs(toolArgs);
        }
        messages.add({'role': 'assistant', 'content': jsonEncode({
          'tool_call': parsed.toolName,
          'tool_call_id': toolCallId,
          'arguments': recordArguments,
        })});
        messages.add({'role': 'user', 'content': 'Tool result for ${parsed.toolName}: $resultStr'});

        toolCalls.last.result = resultStr;
      }

      if (emptyReplyExhausted ||
          emptyReplyPendingRetry ||
          (finalContent.trim().isEmpty && iteration < _maxIterations)) {
        // Never complete a task as success with an empty final reply
        // (#1036): fail the turn and surface a non-empty fallback so
        // callers never persist an empty assistant message.
        _logger.w('LLM returned an empty reply after retry; failing turn');
        _taskManager?.failTask(taskId, _emptyReplyError);
        return AgentResponse(
          content: _emptyReplyFallback,
          toolCalls: toolCalls,
          error: _emptyReplyError,
        );
      }

      if (iteration >= _maxIterations && finalContent.trim().isEmpty) {
        finalContent = 'I completed the required actions. Is there anything else you need help with?';
      }

      // Aggregate tokens from LLM-service per-call tasks created during this
      // run, so the agent-turn task carries real token usage instead of 0
      // (vision next-term §4.2 token transparency).
      var totalTokens = 0;
      var totalCost = 0.0;
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (preRunTaskIds.contains(t.id) || t.id == taskId) continue;
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
        }
      }

      _taskManager?.completeTask(
        taskId,
        tokensUsed: totalTokens,
        estimatedCost: totalCost,
      );
      return AgentResponse(content: finalContent, toolCalls: toolCalls);
    } catch (e) {
      _logger.w('Agent loop error', e);
      _taskManager?.failTask(taskId, e.toString());
      return AgentResponse(
        content: 'An error occurred during processing.',
        toolCalls: toolCalls,
        error: e.toString(),
      );
    }
  }

  /// Streaming variant of [run].
  ///
  /// Like [run], this drives the think→act→observe loop, but instead of
  /// blocking on every LLM call and returning a single [AgentResponse], it
  /// yields text tokens progressively via [LlmService.chatStream] so callers
  /// (e.g. the mentor UI) can render a live, word-by-word reply while tools
  /// are still executing.
  ///
  /// Tool-call markers (`TOOL_CALL:` / `ARGUMENTS:`) are buffered internally
  /// and never surfaced to the caller — only the human-readable text *before*
  /// a tool call is yielded. The [onToolCall] callback (if supplied) is invoked
  /// once per executed tool so the caller can record side-effects (e.g. adding
  /// a system message to conversation memory).
  ///
  /// Token aggregation and task-lifecycle tracking mirror [run]: per-call LLM
  /// tasks created by [LlmService] are aggregated onto the agent-turn task.
  Stream<String> runStream({
    required String userMessage,
    required String studentId,
    required String systemPrompt,
    String feature = 'agent',
    List<Map<String, String>>? history,
    Future<void> Function(AgentToolCall call)? onToolCall,
    String? sessionId,
  }) async* {
    final taskType = LlmTaskType.fromFeature(feature)?.name;
    final taskId = _taskManager?.createTask(
          feature: feature,
          modelId: _modelId,
          taskType: taskType,
          sessionId: sessionId,
        ) ??
        '';
    _taskManager?.startTask(taskId);

    final preRunTaskIds = _taskManager != null
        ? Set<String>.from(_taskManager.tasks.map((t) => t.id))
        : const <String>{};

    final messages = <Map<String, String>>[];
    messages.add({'role': 'system', 'content': _buildAgentSystemPrompt(systemPrompt)});
    if (history != null) {
      messages.addAll(history);
    }
    messages.add({'role': 'user', 'content': userMessage});

    final toolCalls = <AgentToolCall>[];
    var finalContent = '';
    var iteration = 0;
    var emptyReplyRetried = false;
    var emptyReplyPendingRetry = false;
    var emptyReplyExhausted = false;

    try {
      while (iteration < _maxIterations) {
        iteration++;

        // ---- Stream one LLM turn, yielding text progressively ----
        final buffer = StringBuffer();
        var yieldedCount = 0; // chars of [buffer] already emitted to caller

        await for (final chunk in _llmService.chatStream(
          message: messages.last['content']!,
          modelId: _modelId,
          systemPrompt: _buildAgentSystemPrompt(systemPrompt),
          history: messages.sublist(1, messages.length - 1),
          feature: feature,
          sessionId: sessionId,
        )) {
          buffer.write(chunk);
          final current = buffer.toString();

          // Detect the bare `TOOL_CALL:` marker first. A partial marker may
          // appear before the tool name and ARGUMENTS arrive, so we hold back
          // any text from the marker onward to avoid leaking tool-call syntax
          // to the UI.
          final markerMatch = RegExp(r'TOOL_CALL:').firstMatch(current);

          if (markerMatch != null) {
            final toolMatch = RegExp(r'TOOL_CALL:\s*(\S+)').firstMatch(current);
            final argsMatch = toolMatch != null
                ? RegExp(r'ARGUMENTS:\s*(\{.*\})', dotAll: true).firstMatch(current)
                : null;

            if (toolMatch != null && argsMatch != null) {
              // Complete tool call — yield only text before the marker, then
              // break to execute the tool.
              final textBeforeTool = current.substring(0, markerMatch.start);
              // Clamp: a previous chunk may have yielded a partial-marker
              // prefix (e.g. "TOOL") that this chunk completes, leaving
              // yieldedCount past the marker start. min() keeps the slice safe.
              final safeYielded = min(yieldedCount, textBeforeTool.length);
              final remaining = textBeforeTool.substring(safeYielded);
              if (remaining.isNotEmpty) {
                yield remaining;
                finalContent += remaining;
              }
              yieldedCount = current.length;
              break;
            } else {
              // Partial tool call (marker seen but ARGUMENTS incomplete or no
              // tool name yet). Yield text up to the marker, hold the rest.
              final textBeforeMarker = current.substring(0, markerMatch.start);
              final safeYielded = min(yieldedCount, textBeforeMarker.length);
              final remaining = textBeforeMarker.substring(safeYielded);
              if (remaining.isNotEmpty) {
                yield remaining;
                finalContent += remaining;
              }
              yieldedCount = markerMatch.start;
            }
          } else {
            // No tool call marker — yield the new text, holding back any
            // trailing slice that could be a split `TOOL_CALL:` prefix so a
            // partial marker never leaks to the UI (and the next chunk can
            // complete it without a RangeError).
            final holdback = _markerPrefixHoldback(current);
            final safeEnd = current.length - holdback;
            final safeYielded = min(yieldedCount, safeEnd);
            if (safeEnd > safeYielded) {
              final remaining = current.substring(safeYielded, safeEnd);
              yield remaining;
              finalContent += remaining;
              yieldedCount = safeEnd;
            }
          }
        }

        final response = buffer.toString();
        final parsed = _parseResponse(response);

        if (parsed == null || parsed.toolName.isEmpty) {
          if (response.trim().isEmpty) {
            // Empty/whitespace-only streamed reply: retry once, then fail
            // below with a fallback instead of completing as success
            // with nothing yielded (#1036).
            if (!emptyReplyRetried) {
              emptyReplyRetried = true;
              emptyReplyPendingRetry = true;
              _logger.w('LLM returned an empty streamed reply; retrying once');
              continue;
            }
            emptyReplyExhausted = true;
            break;
          }
          emptyReplyPendingRetry = false;
          // No tool call in this turn — streaming is complete. Flush any
          // trailing text withheld by the partial-marker holdback (the stream
          // is over, so it cannot complete a marker). A partial marker, if
          // any, stays held back and is never surfaced.
          final endMarker = RegExp(r'TOOL_CALL:').firstMatch(response);
          final flushEnd = endMarker?.start ?? response.length;
          final safeYielded = min(yieldedCount, flushEnd);
          if (flushEnd > safeYielded) {
            final tail = response.substring(safeYielded, flushEnd);
            yield tail;
            finalContent += tail;
          }
          break;
        }

        emptyReplyPendingRetry = false;
        final tool = _toolRegistry.get(parsed.toolName);
        if (tool == null) {
          finalContent = 'I tried to use a tool "${parsed.toolName}" but it is not available.';
          yield finalContent;
          break;
        }

        Map<String, dynamic> toolArgs = {};
        try {
          toolArgs = parsed.toolArguments.isNotEmpty
              ? jsonDecode(parsed.toolArguments) as Map<String, dynamic>
              : {};
        } catch (e) {
          _logger.w('Failed to parse tool arguments JSON: $e');
          toolArgs = {};
        }

        final toolCallId = const Uuid().v4();
        final toolCall = AgentToolCall(
          id: toolCallId,
          toolName: parsed.toolName,
          arguments: toolArgs,
        );

        // Vision Next-Term §4.1–§4.2: defer PrepTools to off-period execution.
        if (tool is PrepTool && _idleExecutor != null) {
          final confirmation = _prepDeferredMessage;
          toolCall.result = confirmation;
          toolCalls.add(toolCall);

          // Notify caller that the tool was invoked (even though deferred).
          await onToolCall?.call(toolCall);

          await _deferPrepTool(
            tool,
            toolArgs,
            parsed.toolName,
          );
          finalContent += confirmation;
          yield confirmation;
          break;
        }

        dynamic toolResult;
        try {
          toolResult = await tool.execute(toolArgs);
        } catch (e) {
          _logger.w('Tool execution failed: $e');
          toolResult = {'error': e.toString()};
        }

        var resultStr = toolResult is String ? toolResult : jsonEncode(toolResult);
        var recordArguments = parsed.toolArguments;
        if (parsed.toolName == 'switch_provider') {
          // Same redaction as [run]: never echo the new provider's key to
          // the previous provider's model or persist it via [onToolCall].
          resultStr = redactApiKeyValues(resultStr);
          recordArguments = redactApiKeyValues(recordArguments);
          redactApiKeyInArgs(toolArgs);
        }
        toolCall.result = resultStr;
        toolCalls.add(toolCall);

        // Notify caller (e.g. MentorService records a system message).
        await onToolCall?.call(toolCall);

        messages.add({'role': 'assistant', 'content': jsonEncode({
          'tool_call': parsed.toolName,
          'tool_call_id': toolCallId,
          'arguments': recordArguments,
        })});
        messages.add({'role': 'user', 'content': 'Tool result for ${parsed.toolName}: $resultStr'});
      }

      if (emptyReplyExhausted ||
          emptyReplyPendingRetry ||
          (finalContent.trim().isEmpty && iteration < _maxIterations)) {
        // Never complete as success with an empty streamed reply
        // (#1036): fail the task and yield a non-empty fallback so
        // callers (e.g. MentorService) never persist an empty
        // assistant message to conversation memory.
        _logger.w('LLM returned an empty streamed reply after retry; failing turn');
        if (_taskManager != null) {
          _taskManager.failTask(taskId, _emptyReplyError);
        }
        yield _emptyReplyFallback;
        return;
      }

      if (iteration >= _maxIterations && finalContent.trim().isEmpty) {
        finalContent = 'I completed the required actions. Is there anything else you need help with?';
        yield finalContent;
      }

      // Aggregate tokens from LLM-service per-call tasks created during this
      // run, so the agent-turn task carries real token usage instead of 0
      // (vision next-term §4.2 token transparency).
      var totalTokens = 0;
      var totalCost = 0.0;
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (preRunTaskIds.contains(t.id) || t.id == taskId) continue;
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
        }
      }

      _taskManager?.completeTask(
        taskId,
        tokensUsed: totalTokens,
        estimatedCost: totalCost,
      );
    } catch (e) {
      _logger.w('Agent loop stream error', e);
      if (_taskManager != null) {
        _taskManager.failTask(taskId, e.toString());
      }
      yield 'An error occurred during processing.';
    }
  }

  /// User-visible fallback when the model returns only empty/whitespace
  /// replies even after one retry (#1036). The turn is failed, not
  /// completed, and this non-empty text is what callers surface/persist.
  static const String _emptyReplyFallback =
      "I didn't receive a response. Please try again.";
  static const String _emptyReplyError = 'Empty LLM reply';

  /// Message yielded to the student when a [PrepTool] is deferred to the
  /// [IdleExecutor] for off-period execution (Vision Next-Term §4.1–§4.2).
  static const String _prepDeferredMessage =
      "I'll prepare this while you're away and have it ready before your next lesson.";

  /// Bare tool-call marker. `chatStream` yields per-SSE-delta content, so a
  /// token-level split can deliver e.g. `"TOOL"` in one chunk and
  /// `"_CALL: …"` in the next. The streaming loop must never emit a chunk
  /// that could be a partial marker, and must never slice already-yielded
  /// text out of a shorter pre-marker prefix (RangeError).
  static const String _toolMarker = 'TOOL_CALL:';

  /// Length of the longest trailing slice of [text] that is a strict prefix
  /// of [_toolMarker] (e.g. `"TOOL"` → 4). That slice is held back from the
  /// caller until the next chunk proves whether it completes the marker.
  /// Returns 0 when no holdback is needed.
  static int _markerPrefixHoldback(String text) {
    final maxLen = min(text.length, _toolMarker.length - 1);
    for (var len = maxLen; len > 0; len--) {
      if (_toolMarker.startsWith(text.substring(text.length - len))) {
        return len;
      }
    }
    return 0;
  }

  /// Enqueues a [PrepTool] into the [_idleExecutor] for off-period execution,
  /// passing the tool's token estimates, CPU class, feature, and subject scope
  /// so the budget scheduler can gate and attribute the work correctly.
  Future<void> _deferPrepTool(
    PrepTool tool,
    Map<String, dynamic> args,
    String toolName,
  ) async {
    assert(_idleExecutor != null, 'IdleExecutor must be wired to defer prep tools');
    final subjectId = args['subjectId'] as String?;
    await _idleExecutor!.enqueuePrepTool(
      '$toolName (preparation)',
      () async {
        final result = await tool.execute(args);
        return result is Map<String, dynamic>
            ? result
            : {'result': result.toString()};
      },
      requiresHeavy: tool.cpuClass != PrepCpuClass.light,
      feature: tool.prepCategory.taskTypeKey,
      taskType: tool.prepCategory.taskTypeKey,
      subjectId: subjectId,
      estimatedInputTokens: tool.estimatedInputTokens,
      estimatedOutputTokens: tool.estimatedOutputTokens,
    );
    _logger.d('Deferred prep tool "$toolName" to IdleExecutor for off-period execution');
  }

  String _buildAgentSystemPrompt(String basePrompt) {
    final toolDescriptions = _toolRegistry.toolDescriptions;
    final toolsJson = jsonEncode(toolDescriptions);
    return '$basePrompt\n\nYou have access to the following tools. When you need to use a tool, respond with exactly:\nTOOL_CALL: tool_name\nARGUMENTS: {"key": "value"}\n\nAvailable tools:\n$toolsJson\n\nIf no tool is needed, respond normally. You can call multiple tools sequentially.';
  }

  _ParsedResponse? _parseResponse(String response) {
    final toolMatch = RegExp(r'TOOL_CALL:\s*(\S+)').firstMatch(response);
    if (toolMatch != null) {
      final toolName = toolMatch.group(1)!.trim();
      final argsMatch = RegExp(r'ARGUMENTS:\s*(\{.*\})', dotAll: true).firstMatch(response);
      final args = argsMatch != null ? argsMatch.group(1)!.trim() : '{}';
      return _ParsedResponse(toolName: toolName, toolArguments: args);
    }

    try {
      final jsonMatch = RegExp(r'```(?:json)?\s*(\{.*?\})\s*```', dotAll: true).firstMatch(response);
      final jsonStr = jsonMatch != null ? jsonMatch.group(1)!.trim() : response.trim();
      final parsed = jsonDecode(jsonStr);
      if (parsed is Map<String, dynamic>) {
        final toolName = parsed['tool'] as String? ?? parsed['tool_call'] as String? ?? '';
        final args = parsed['arguments'] ?? parsed['args'] ?? <String, dynamic>{};
        final argsStr = args is String ? args : jsonEncode(args);
        if (toolName.isNotEmpty) {
          return _ParsedResponse(toolName: toolName, toolArguments: argsStr);
        }
      }
    } catch (e) {
      _logger.w('Failed to parse inline JSON tool call: $e');
    }

    return null;
  }
}

class _ParsedResponse {
  final String toolName;
  final String toolArguments;
  _ParsedResponse({required this.toolName, required this.toolArguments});
}

class AgentToolCall {
  final String id;
  final String toolName;
  final Map<String, dynamic> arguments;
  String? result;

  AgentToolCall({
    required this.id,
    required this.toolName,
    required this.arguments,
    this.result,
  });
}

class AgentResponse {
  final String content;
  final List<AgentToolCall> toolCalls;
  final String? error;

  AgentResponse({
    required this.content,
    required this.toolCalls,
    this.error,
  });
}
