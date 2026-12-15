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

  /// Default cap on a single tool result appended to agent history
  /// (issue #1768). Results larger than this are elided with an explicit
  /// truncation marker instead of being re-sent verbatim every iteration.
  @visibleForTesting
  static const int defaultMaxToolResultChars = 8000;

  /// Default token budget for the whole message list re-sent to the model
  /// on every iteration (issue #1768), estimated at ~4 chars per token.
  /// Oldest tool observations are elided first once it is crossed.
  @visibleForTesting
  static const int defaultMaxContextTokenBudget = 32000;

  final LlmService _llmService;
  final String _modelId;
  final ToolRegistry _toolRegistry;
  final LlmTaskManager? _taskManager;
  final int _maxToolResultChars;
  final int _maxContextTokenBudget;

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
    int maxToolResultChars = defaultMaxToolResultChars,
    int maxContextTokenBudget = defaultMaxContextTokenBudget,
  })  : _llmService = llmService,
        _modelId = modelId,
        _toolRegistry = toolRegistry,
        _taskManager = taskManager,
        _idleExecutor = idleExecutor,
        // Non-positive values fall back to the defaults rather than
        // disabling the bound entirely (issue #1768).
        _maxToolResultChars = maxToolResultChars > 0
            ? maxToolResultChars
            : defaultMaxToolResultChars,
        _maxContextTokenBudget = maxContextTokenBudget > 0
            ? maxContextTokenBudget
            : defaultMaxContextTokenBudget;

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
  }) {
    // Run attribution (issue #1761): publish this run's id in the zone so
    // every per-call task created by [LlmService] (or by a tool) during the
    // turn is stamped with it, and the aggregated parent sums only those
    // children — never concurrent runs sharing the same [LlmTaskManager].
    // Mirrors the [IdleExecutor] zone mechanism (#575).
    final attributionId = 'agent_${const Uuid().v4()}';
    return runZoned(
      () => _runInternal(
        userMessage: userMessage,
        studentId: studentId,
        systemPrompt: systemPrompt,
        feature: feature,
        history: history,
        sessionId: sessionId,
        attributionId: attributionId,
      ),
      zoneValues: {runAttributionKey: attributionId},
    );
  }

  Future<AgentResponse> _runInternal({
    required String userMessage,
    required String studentId,
    required String systemPrompt,
    required String feature,
    required String attributionId,
    List<Map<String, String>>? history,
    String? sessionId,
  }) async {
    final taskType = LlmTaskType.fromFeature(feature)?.name;
    final taskId = _taskManager?.createTask(
      feature: feature,
      modelId: _modelId,
      taskType: taskType,
      sessionId: sessionId,
      description: _contextBudgetDescription,
    ) ?? '';
    _taskManager?.startTask(taskId);

    final messages = <Map<String, String>>[];
    messages.add({'role': 'system', 'content': _buildAgentSystemPrompt(systemPrompt)});
    if (history != null) {
      messages.addAll(history);
    }
    messages.add({'role': 'user', 'content': userMessage});

    final toolCalls = <AgentToolCall>[];
    var finalContent = '';
    var iteration = 0;
    _enforceContextBudget(messages);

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
          finalContent = response;
          break;
        }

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
        // Cap what enters (and is re-sent from) history (issue #1768).
        resultStr = _truncateToolResult(resultStr);
        messages.add({'role': 'assistant', 'content': jsonEncode({
          'tool_call': parsed.toolName,
          'tool_call_id': toolCallId,
          'arguments': recordArguments,
        })});
        messages.add({'role': 'user', 'content': 'Tool result for ${parsed.toolName}: $resultStr'});
        _enforceContextBudget(messages);

        toolCalls.last.result = resultStr;
      }

      if (iteration >= _maxIterations && finalContent.isEmpty) {
        finalContent = 'I completed the required actions. Is there anything else you need help with?';
      }

      // Aggregate only this run's own per-call tasks (issue #1761), so the
      // agent-turn task carries real token usage without sweeping in
      // concurrent runs that merely overlapped this turn.
      _completeAggregatedRunTask(taskId, attributionId);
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
  }) {
    // Run attribution (issue #1761): an async* generator runs in its
    // *listener's* zone, so wrapping generator creation in [runZoned] would
    // lose the zone before the first chunk. Bridge through a controller
    // instead: on listen, subscribe to the internal generator *inside* the
    // run's zone so every per-call task it creates is stamped with this
    // run's attribution id (mirrors the [IdleExecutor] zone mechanism,
    // #575). Cancellation/pause flow back to the inner subscription.
    final controller = StreamController<String>();
    StreamSubscription<String>? subscription;
    controller
      ..onListen = () {
        final attributionId = 'agent_${const Uuid().v4()}';
        subscription = runZoned(
          () => _runStreamInternal(
            userMessage: userMessage,
            studentId: studentId,
            systemPrompt: systemPrompt,
            feature: feature,
            history: history,
            onToolCall: onToolCall,
            sessionId: sessionId,
            attributionId: attributionId,
          ).listen(
            controller.add,
            onError: controller.addError,
            onDone: () {
              if (!controller.isClosed) controller.close();
            },
          ),
          zoneValues: {runAttributionKey: attributionId},
        );
      }
      ..onPause = () {
        subscription?.pause();
      }
      ..onResume = () {
        subscription?.resume();
      }
      ..onCancel = () async {
        await subscription?.cancel();
      };
    return controller.stream;
  }

  Stream<String> _runStreamInternal({
    required String userMessage,
    required String studentId,
    required String systemPrompt,
    required String feature,
    required String attributionId,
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
          description: _contextBudgetDescription,
        ) ??
        '';
    _taskManager?.startTask(taskId);

    final messages = <Map<String, String>>[];
    messages.add({'role': 'system', 'content': _buildAgentSystemPrompt(systemPrompt)});
    if (history != null) {
      messages.addAll(history);
    }
    messages.add({'role': 'user', 'content': userMessage});

    final toolCalls = <AgentToolCall>[];
    var finalContent = '';
    var iteration = 0;
    _enforceContextBudget(messages);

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
          final strict = _strictToolCallMatch(_blankQuotedCode(current));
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
        // Cap what enters (and is re-sent from) history (issue #1768).
        resultStr = _truncateToolResult(resultStr);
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
        _enforceContextBudget(messages);
      }

      if (iteration >= _maxIterations && finalContent.isEmpty) {
        finalContent = 'I completed the required actions. Is there anything else you need help with?';
        yield finalContent;
      }

      // Aggregate only this run's own per-call tasks (issue #1761), so the
      // agent-turn task carries real token usage without sweeping in
      // concurrent runs that merely overlapped this turn.
      _completeAggregatedRunTask(taskId, attributionId);
    } catch (e) {
      _logger.w('Agent loop stream error', e);
      if (_taskManager != null) {
        _taskManager.failTask(taskId, e.toString());
      }
      yield 'An error occurred during processing.';
    }
  }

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
  static _StrictToolCallMatch _strictToolCallMatch(String sanitized) {
    final toolMatch = _toolCallLinePattern.firstMatch(sanitized);
    if (toolMatch == null) {
      return const _StrictToolCallMatch.none();
    }
    final markerStart = toolMatch.start;
    final afterTool = toolMatch.end;

    // Bind ARGUMENTS only to THIS marker (issue #1896): search stops at the
    // next line-anchored TOOL_CALL marker, so a marker with no ARGUMENTS of
    // its own can never borrow a later call's arguments and execute the
    // wrong tool with them. Such a marker stays markerOnly (not executed).
    final nextMarker = _toolCallLinePattern.firstMatch(
      sanitized.substring(afterTool),
    );
    final segmentEnd = nextMarker == null
        ? sanitized.length
        : afterTool + nextMarker.start;
    final argsLabel = _argumentsLabelPattern.firstMatch(
      sanitized.substring(afterTool, segmentEnd),
    );
    if (argsLabel == null) {
      return _StrictToolCallMatch.markerOnly(markerStart);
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
      return _StrictToolCallMatch.markerOnly(markerStart);
    }
    final payloadEnd = _balancedJsonObjectEnd(sanitized, i);
    if (payloadEnd == null || payloadEnd > segmentEnd) {
      return _StrictToolCallMatch.markerOnly(markerStart);
    }
    final payload = sanitized.substring(i, payloadEnd);
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (e) {
      _logger.w('TOOL_CALL ARGUMENTS payload is not valid JSON: $e');
      return _StrictToolCallMatch.markerOnly(markerStart);
    }
    if (decoded is! Map<String, dynamic>) {
      return _StrictToolCallMatch.markerOnly(markerStart);
    }
    return _StrictToolCallMatch.complete(
      _ParsedResponse(
        toolName: toolMatch.group(1)!,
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

  /// Portal-visible description of the agent-turn task carrying the context
  /// budget in force (issue #1768), so students can see why a long turn's
  /// older tool output was elided.
  String get _contextBudgetDescription =>
      'Agent turn (context budget: $_maxContextTokenBudget tokens, '
      'max tool result: $_maxToolResultChars chars)';

  /// Completes the agent-turn parent task with the summed tokens/cost of
  /// ONLY this run's per-call child tasks (issue #1761): tasks stamped with
  /// this run's [attributionId] in the zone. Concurrent runs sharing the
  /// [LlmTaskManager] — including their aggregated parents, whose totals are
  /// already sums of their own children — are never swept in.
  void _completeAggregatedRunTask(String taskId, String attributionId) {
    final manager = _taskManager;
    if (manager == null) return;
    var totalTokens = 0;
    var totalCost = 0.0;
    for (final t in manager.tasks) {
      if (t.id == taskId || t.isAggregatedParent) continue;
      if (t.attributionId != attributionId) continue;
      totalTokens += t.tokensUsed;
      totalCost += t.estimatedCost;
    }
    manager.completeAggregatedTask(
      taskId,
      tokensUsed: totalTokens,
      estimatedCost: totalCost,
    );
    _logger.d(
      'Aggregated $totalTokens tokens (cost $totalCost) from this run\'s '
      'own per-call tasks onto agent task $taskId',
    );
  }

  /// Caps a single tool result at [_maxToolResultChars] characters with an
  /// explicit truncation marker, so oversized output (full source chunks,
  /// raw document text) is not re-sent verbatim on every iteration
  /// (issue #1768). The returned string never exceeds the cap.
  String _truncateToolResult(String result) {
    if (result.length <= _maxToolResultChars) return result;
    final marker =
        '\n[... tool result truncated: showing first part of '
        '${result.length} chars ...]';
    _logger.w(
      'Truncated oversized tool result from ${result.length} to '
      '$_maxToolResultChars chars',
    );
    final keep = _maxToolResultChars - marker.length;
    if (keep <= 0) {
      return marker.substring(0, min(_maxToolResultChars, marker.length));
    }
    return '${result.substring(0, keep)}$marker';
  }

  static int _estimateTokens(String text) => (text.length + 3) ~/ 4;

  static int _estimateMessagesTokens(List<Map<String, String>> messages) {
    var total = 0;
    for (final m in messages) {
      total += _estimateTokens(m['content'] ?? '');
    }
    return total;
  }

  /// Enforces [_maxContextTokenBudget] over [messages] before the next LLM
  /// call (issue #1768): oldest tool observations are elided first (keeping
  /// the tool-call record, replacing only the result payload); only if the
  /// history itself still overruns are the oldest messages after the system
  /// prompt dropped. The system prompt and the current (last) message are
  /// always retained.
  void _enforceContextBudget(List<Map<String, String>> messages) {
    var total = _estimateMessagesTokens(messages);
    if (total <= _maxContextTokenBudget) return;
    const elidedNote =
        '[Tool result elided to stay within the agent context token budget.]';
    for (var i = 1; i < messages.length && total > _maxContextTokenBudget; i++) {
      final content = messages[i]['content'] ?? '';
      if (messages[i]['role'] != 'user' ||
          !content.startsWith('Tool result for ') ||
          content.endsWith(elidedNote)) {
        continue;
      }
      final colon = content.indexOf(': ');
      final prefix = colon >= 0 ? content.substring(0, colon + 2) : 'Tool result: ';
      final replacement = '$prefix$elidedNote';
      total += _estimateTokens(replacement) - _estimateTokens(content);
      messages[i] = {'role': messages[i]['role']!, 'content': replacement};
      _logger.w(
        'Elided oldest tool observation to stay within context token '
        'budget $_maxContextTokenBudget',
      );
    }
    while (total > _maxContextTokenBudget && messages.length > 2) {
      final removed = messages.removeAt(1);
      total -= _estimateTokens(removed['content'] ?? '');
      _logger.w(
        'Dropped oldest message to stay within context token budget '
        '$_maxContextTokenBudget',
      );
    }
    if (total > _maxContextTokenBudget) {
      _logger.w(
        'Agent history still over context token budget '
        '$_maxContextTokenBudget after elision (estimated $total tokens)',
      );
    }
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
    // ordinary text, never an invocation.
    final strict = _strictToolCallMatch(_blankQuotedCode(response));
    if (strict.parsed != null) {
      return strict.parsed;
    }
    if (strict.markerStart != null) {
      _logger.w(
        'Ignoring line-anchored TOOL_CALL without a valid ARGUMENTS object',
      );
      return null;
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

/// Outcome of the strict tool-call scan in [AgentLoop._strictToolCallMatch].
class _StrictToolCallMatch {
  /// The executable call, set only when a line-anchored marker has an
  /// ARGUMENTS payload decoding to a `Map<String, dynamic>`.
  final _ParsedResponse? parsed;

  /// Start offset of a line-anchored marker, set even when [parsed] is
  /// null (incomplete or invalid arguments).
  final int? markerStart;

  const _StrictToolCallMatch.none()
      : parsed = null,
        markerStart = null;

  const _StrictToolCallMatch.markerOnly(this.markerStart) : parsed = null;

  const _StrictToolCallMatch.complete(this.parsed, this.markerStart);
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
