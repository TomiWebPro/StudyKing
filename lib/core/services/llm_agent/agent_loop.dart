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
    // True when the last model turn was a tool call whose ARGUMENTS could not
    // be used: if the iteration cap is hit, end with an explicit error
    // instead of the generic completion line (#2434).
    var lastArgumentError = false;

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
          lastArgumentError = false;
          finalContent = response;
          break;
        }

        final decoded = _resolveToolArguments(parsed);
        if (decoded.error != null) {
          _logger.w(
            'Invalid tool arguments for "${parsed.toolName}": ${decoded.error}',
          );
          _recordInvalidArguments(messages, parsed, decoded.error!);
          lastArgumentError = true;
          continue;
        }
        final toolArgs = decoded.args!;
        lastArgumentError = false;

        final tool = _toolRegistry.get(parsed.toolName);
        if (tool == null) {
          finalContent = 'I tried to use a tool "${parsed.toolName}" but it is not available.';
          break;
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

        var resultStr = _encodeToolResult(toolResult, parsed.toolName);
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

      if (iteration >= _maxIterations && finalContent.isEmpty) {
        finalContent = lastArgumentError
            ? _invalidArgumentsFinalMessage
            : 'I completed the required actions. Is there anything else you need help with?';
      } else if (iteration >= _maxIterations && lastArgumentError) {
        finalContent = '$finalContent\n$_invalidArgumentsFinalMessage';
      }

      // Aggregate tokens from LLM-service per-call tasks created during this
      // run, so the agent-turn task carries real token usage instead of 0
      // (vision next-term §4.2 token transparency). The parent is flagged
      // as aggregated (#889) so portal totals count the children once
      // instead of parent + children.
      var totalTokens = 0;
      var totalCost = 0.0;
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (preRunTaskIds.contains(t.id) || t.id == taskId) continue;
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
        }
      }

      _taskManager?.completeAggregatedTask(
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
    // True when the last model turn was a tool call whose ARGUMENTS could not
    // be used: if the iteration cap is hit, end with an explicit error
    // instead of the generic completion line (#2434).
    var lastArgumentError = false;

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

          // Detect a strict tool-call marker first: line-anchored, outside
          // fenced/inline code, with an ARGUMENTS object that decodes to a
          // Map (see [_strictToolCallMatch]). A partial marker may appear
          // before the tool name and ARGUMENTS arrive, so we hold back any
          // text from the marker onward to avoid leaking tool-call syntax
          // to the UI. A TOOL_CALL merely quoted in prose or a code fence
          // has no strict match here and is streamed as ordinary text.
          final strict = _strictToolCallMatch(_blankQuotedCode(current), current);
          final markerStart = strict.markerStart;

          if (markerStart != null) {
            // Yield only text before the marker. Clamp: a previous chunk
            // may have yielded a partial-marker prefix (e.g. "TOOL") that
            // this chunk completes, leaving yieldedCount past the marker
            // start. min() keeps the slice safe.
            final textBeforeMarker = current.substring(0, markerStart);
            final safeYielded = min(yieldedCount, textBeforeMarker.length);
            final remaining = textBeforeMarker.substring(safeYielded);
            if (remaining.isNotEmpty) {
              yield remaining;
              finalContent += remaining;
            }
            if (strict.parsed != null) {
              // Complete tool call — break to execute the tool.
              yieldedCount = current.length;
              break;
            }
            // Partial/invalid tool call (marker seen but ARGUMENTS not yet
            // a decodable object). Hold text from the marker onward.
            yieldedCount = markerStart;
          } else {
            // No tool call marker — yield the new text, holding back any
            // trailing slice that could be a split `TOOL_CALL:` prefix so a
            // partial marker never leaks to the UI (and the next chunk can
            // complete it without a RangeError).
            final holdback = _trailingMarkerHoldback(current);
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
          lastArgumentError = false;
          // No tool call in this turn — streaming is complete. Flush any
          // trailing text withheld by the partial-marker holdback (the stream
          // is over, so it cannot complete a marker). A partial marker, if
          // any, stays held back and is never surfaced.
          final endMarker =
              _toolCallBareLinePattern.firstMatch(_blankQuotedCode(response));
          final flushEnd = endMarker?.start ?? response.length;
          final safeYielded = min(yieldedCount, flushEnd);
          if (flushEnd > safeYielded) {
            final tail = response.substring(safeYielded, flushEnd);
            yield tail;
            finalContent += tail;
          }
          break;
        }

        final decoded = _resolveToolArguments(parsed);
        if (decoded.error != null) {
          _logger.w(
            'Invalid tool arguments for "${parsed.toolName}": ${decoded.error}',
          );
          _recordInvalidArguments(messages, parsed, decoded.error!);
          lastArgumentError = true;
          continue;
        }
        final toolArgs = decoded.args!;
        lastArgumentError = false;

        final tool = _toolRegistry.get(parsed.toolName);
        if (tool == null) {
          finalContent = 'I tried to use a tool "${parsed.toolName}" but it is not available.';
          yield finalContent;
          break;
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

        var resultStr = _encodeToolResult(toolResult, parsed.toolName);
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

      if (iteration >= _maxIterations && finalContent.isEmpty) {
        finalContent = lastArgumentError
            ? _invalidArgumentsFinalMessage
            : 'I completed the required actions. Is there anything else you need help with?';
        yield finalContent;
      } else if (iteration >= _maxIterations && lastArgumentError) {
        yield _invalidArgumentsFinalMessage;
      }

      // Aggregate tokens from LLM-service per-call tasks created during this
      // run, so the agent-turn task carries real token usage instead of 0
      // (vision next-term §4.2 token transparency). Flagged as aggregated
      // (#889) so portal totals count the children once.
      var totalTokens = 0;
      var totalCost = 0.0;
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (preRunTaskIds.contains(t.id) || t.id == taskId) continue;
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
        }
      }

      _taskManager?.completeAggregatedTask(
        taskId,
        tokensUsed: totalTokens,
        estimatedCost: totalCost,
      );
    } catch (e) {
      _logger.w('Agent loop stream error', e);
      if (_taskManager != null) {
        _taskManager.failTask(taskId, e.toString());
      }
      // Propagate the failure instead of yielding it as assistant text
      // (issue #2169): callers already handle stream errors and show the
      // error in the UI, while a yielded error string would be buffered and
      // persisted as a genuine assistant reply (MentorService writes it to
      // conversation memory and the session summary).
      rethrow;
    }
  }

  /// Message yielded to the student when a [PrepTool] is deferred to the
  /// [IdleExecutor] for off-period execution (Vision Next-Term §4.1–§4.2).
  static const String _prepDeferredMessage =
      "I'll prepare this while you're away and have it ready before your next lesson.";

  /// Correction fed back to the model when its TOOL_CALL ARGUMENTS could not
  /// be used, so it can retry instead of the loop executing the tool on
  /// defaults or leaking the raw marker as the answer (#2137, #2434).
  static const String _invalidArgumentsRetryHint =
      'ARGUMENTS was not valid JSON; retry with a JSON object';

  /// Explicit end-of-turn error when the iteration cap is reached while the
  /// model keeps producing unusable tool arguments (#2434). Never a generic
  /// success line in that case.
  static const String _invalidArgumentsFinalMessage =
      'I could not complete that request: the tool arguments I generated '
      'were not valid JSON.';

  /// Decodes the ARGUMENTS payload of [parsed] into a map, or reports why it
  /// cannot be used.
  ///
  /// A malformed strict call carries its own error. Otherwise the payload
  /// must still decode to a JSON object: the inline-JSON fallback can hand
  /// back a string, list or number, and casting that to a Map would throw
  /// (#2137).
  static ({Map<String, dynamic>? args, String? error}) _resolveToolArguments(
    _ParsedResponse parsed,
  ) {
    if (parsed.argumentError != null) {
      return (args: null, error: parsed.argumentError);
    }
    if (parsed.toolArguments.isEmpty) {
      return (args: <String, dynamic>{}, error: null);
    }
    try {
      final decoded = jsonDecode(parsed.toolArguments);
      if (decoded is! Map<String, dynamic>) {
        return (
          args: null,
          error: 'ARGUMENTS must be a JSON object, '
              'got ${decoded.runtimeType}',
        );
      }
      return (args: decoded, error: null);
    } catch (e) {
      return (args: null, error: e.toString());
    }
  }

  /// Appends the corrective observation for a tool call whose ARGUMENTS
  /// could not be used.
  ///
  /// The tool never executes with empty defaults (#2137) and the raw marker
  /// is never surfaced as assistant content (#2434): the model sees the
  /// error in the same transcript shape as a real tool result and gets a
  /// chance to retry. Key material in the recorded payload is redacted.
  void _recordInvalidArguments(
    List<Map<String, String>> messages,
    _ParsedResponse parsed,
    String error,
  ) {
    final toolCallId = const Uuid().v4();
    final recordedArguments = redactApiKeyValues(parsed.toolArguments);
    final payload = redactApiKeyValues(
      jsonEncode({'error': 'invalid arguments: $error'}),
    );
    messages.add({
      'role': 'assistant',
      'content': jsonEncode({
        'tool_call': parsed.toolName,
        'tool_call_id': toolCallId,
        'arguments': recordedArguments,
      }),
    });
    messages.add({
      'role': 'user',
      'content': 'Tool result for ${parsed.toolName}: $payload',
    });
  }

  /// Encodes a tool result for the model observation.
  ///
  /// [AgentTool.execute] returns `dynamic` with no JSON-encodability
  /// contract, so a tool can legitimately produce a value `jsonEncode`
  /// rejects (e.g. `double.nan`, a `DateTime`, a model object). Encoding
  /// must never abort the whole turn: the tool's side effects are already
  /// committed and the model would never receive the observation (#1925).
  /// Falls back to [Object.toString] and logs instead.
  String _encodeToolResult(dynamic toolResult, String toolName) {
    if (toolResult is String) return toolResult;
    try {
      return jsonEncode(toolResult);
    } on JsonUnsupportedObjectError catch (e) {
      _logger.w(
        'Tool "$toolName" returned a non-encodable result; '
        'falling back to toString()',
        e,
      );
      return toolResult.toString();
    }
  }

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

  /// Holdback for a trailing line that could still become a strict marker:
  /// a prefix of `TOOL_CALL:` at a line start, or `TOOL_CALL:` plus blanks
  /// with the tool name not yet arrived (e.g. a chunk ending exactly at
  /// `"TOOL_CALL: "`). Falls back to [_markerPrefixHoldback] otherwise.
  static int _trailingMarkerHoldback(String text) {
    final lineStart = text.lastIndexOf('\n') + 1;
    final tail = text.substring(lineStart);
    final stripped = tail.replaceFirst(RegExp(r'^[ \t]{0,3}'), '');
    if (stripped.isNotEmpty && _toolMarker.startsWith(stripped)) {
      return tail.length;
    }
    if (RegExp(r'^TOOL_CALL:[ \t]*$').hasMatch(stripped)) {
      return tail.length;
    }
    return _markerPrefixHoldback(text);
  }

  /// A tool-call marker counts as an invocation only at the start of a line
  /// (up to three leading spaces, matching the "respond with exactly:"
  /// format in [_buildAgentSystemPrompt]).
  static final RegExp _toolCallLinePattern = RegExp(
    r'^[ \t]{0,3}TOOL_CALL:[ \t]*([A-Za-z_][A-Za-z0-9_]*)',
    multiLine: true,
  );

  /// Line-anchored marker without requiring the tool name: used at end of
  /// stream so a trailing partial marker is never surfaced.
  static final RegExp _toolCallBareLinePattern = RegExp(
    r'^[ \t]{0,3}TOOL_CALL:',
    multiLine: true,
  );

  static final RegExp _argumentsLabelPattern = RegExp(
    r'^[ \t]{0,3}ARGUMENTS:[ \t]*',
    multiLine: true,
  );

  /// Fenced code blocks (closed, or to end of text when unclosed) and
  /// inline-code spans. Tool-call text inside these is an illustration the
  /// model is showing the student, not an invocation.
  static final RegExp _codeSpanPattern = RegExp(
    r'```[\s\S]*?(?:```|$)|``[\s\S]*?``|`[^`\n]*`',
  );

  /// Returns [text] with every fenced/inline code span blanked to spaces
  /// (newlines preserved, length unchanged) so scanning offsets still map
  /// onto the original text.
  static String _blankQuotedCode(String text) {
    return text.replaceAllMapped(_codeSpanPattern, (match) {
      return match
          .group(0)!
          .split('')
          .map((ch) => ch == '\n' ? '\n' : ' ')
          .join();
    });
  }

  /// Shared strict matcher for [run] and [runStream]: finds the first
  /// line-anchored `TOOL_CALL:` in sanitized text (code spans already
  /// blanked by [_blankQuotedCode]) followed by an `ARGUMENTS:` payload
  /// that decodes to a JSON object. [markerStart] is set whenever a
  /// line-anchored marker is present — even when incomplete/invalid — so
  /// streaming can hold back tool-call syntax; [parsed] is set only for a
  /// complete, valid call.
  ///
  /// [sanitized] is only used to LOCATE the marker: blanking replaces code
  /// spans with spaces but keeps offsets, so the payload is sliced from
  /// [original] and backticks/fenced blocks inside ARGUMENTS survive intact
  /// (#1924).
  static _StrictToolCallMatch _strictToolCallMatch(
    String sanitized,
    String original,
  ) {
    final toolMatch = _toolCallLinePattern.firstMatch(sanitized);
    if (toolMatch == null) {
      return const _StrictToolCallMatch.none();
    }
    final markerStart = toolMatch.start;
    final toolName = toolMatch.group(1)!;
    final afterTool = toolMatch.end;

    final argsLabel =
        _argumentsLabelPattern.firstMatch(sanitized.substring(afterTool));
    if (argsLabel == null) {
      return _StrictToolCallMatch.markerOnly(markerStart, toolName);
    }
    var i = afterTool + argsLabel.end;
    while (i < sanitized.length &&
        (sanitized[i] == ' ' ||
            sanitized[i] == '\t' ||
            sanitized[i] == '\n' ||
            sanitized[i] == '\r')) {
      i++;
    }
    if (i >= sanitized.length || sanitized[i] != '{') {
      return _StrictToolCallMatch.markerOnly(markerStart, toolName);
    }
    final payloadEnd = _balancedJsonObjectEnd(original, i);
    if (payloadEnd == null) {
      return _StrictToolCallMatch.markerOnly(markerStart, toolName);
    }
    final payload = original.substring(i, payloadEnd);
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (e) {
      _logger.w('TOOL_CALL ARGUMENTS payload is not valid JSON: $e');
      return _StrictToolCallMatch.markerOnly(markerStart, toolName);
    }
    if (decoded is! Map<String, dynamic>) {
      return _StrictToolCallMatch.markerOnly(markerStart, toolName);
    }
    return _StrictToolCallMatch.complete(
      _ParsedResponse(
        toolName: toolName,
        toolArguments: payload,
      ),
      markerStart,
    );
  }

  /// Index just past the balanced `{...}` object starting at [start]
  /// (string- and escape-aware), or null when it never closes.
  static int? _balancedJsonObjectEnd(String text, int start) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < text.length; i++) {
      final ch = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) return i + 1;
      }
    }
    return null;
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
    // Strict TOOL_CALL path: code fences / inline-code quotes are blanked
    // and the marker must be line-anchored with a decodable ARGUMENTS
    // object, so an illustrative TOOL_CALL in prose or a code fence is
    // ordinary text, never an invocation. The sanitized text only locates
    // the marker; the ARGUMENTS payload is sliced from [response] (#1924).
    final sanitized = _blankQuotedCode(response);
    final strict = _strictToolCallMatch(sanitized, response);
    if (strict.parsed != null) {
      return strict.parsed;
    }
    if (strict.markerStart != null) {
      // A real marker with unusable ARGUMENTS: never hand the raw marker
      // back as assistant content. The caller feeds a corrective observation
      // to the model instead (#2434).
      _logger.w(
        'TOOL_CALL with invalid ARGUMENTS; asking the model to retry',
      );
      return _ParsedResponse(
        toolName: strict.toolName ?? 'unknown',
        toolArguments: '',
        argumentError: _invalidArgumentsRetryHint,
      );
    }
    if (_toolCallBareLinePattern.hasMatch(sanitized)) {
      _logger.w('TOOL_CALL without a tool name; asking the model to retry');
      return _ParsedResponse(
        toolName: 'unknown',
        toolArguments: '',
        argumentError: _invalidArgumentsRetryHint,
      );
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

  /// Non-null when a line-anchored TOOL_CALL marker was seen but its
  /// ARGUMENTS could not be used (missing, not JSON, or not an object).
  /// Such a call must never execute; the error is fed back to the model.
  final String? argumentError;

  _ParsedResponse({
    required this.toolName,
    required this.toolArguments,
    this.argumentError,
  });
}

/// Outcome of the strict tool-call scan in [AgentLoop._strictToolCallMatch].
class _StrictToolCallMatch {
  /// The executable call, set only when a line-anchored marker has an
  /// ARGUMENTS payload decoding to a `Map<String, dynamic>`.
  final _ParsedResponse? parsed;

  /// Start offset of a line-anchored marker, set even when [parsed] is
  /// null (incomplete or invalid arguments).
  final int? markerStart;

  /// Tool name of the line-anchored marker, set even when [parsed] is null,
  /// so a malformed call can be reported back to the model by name.
  final String? toolName;

  const _StrictToolCallMatch.none()
      : parsed = null,
        markerStart = null,
        toolName = null;

  const _StrictToolCallMatch.markerOnly(this.markerStart, this.toolName)
      : parsed = null;

  const _StrictToolCallMatch.complete(this.parsed, this.markerStart)
      : toolName = null;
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
