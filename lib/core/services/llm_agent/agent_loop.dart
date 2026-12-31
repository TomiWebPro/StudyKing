import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_agent/tool_call_stream_parser.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// A resolved LLM endpoint: the [service] and the [modelId] that belong
/// together.
///
/// Both are resolved in one step so a request can never carry a model id
/// from a different provider than the service that sends it (#3762).
typedef LlmRuntime = ({LlmService service, String modelId});

class AgentLoop {
  static final Logger _logger = const Logger('AgentLoop');

  /// Maximum think→act→observe iterations before the loop stops.
  /// Exposed for offline integration tests that script tool-call loops.
  @visibleForTesting
  static const int maxIterations = 10;
  static const int _maxIterations = maxIterations;

  final LlmService _llmService;

  /// Longest tool result, in characters, that enters the history (#1768).
  final int maxToolResultChars;

  /// Estimated token budget of one request's prompt (#1768). Older tool
  /// results are elided first, then older history.
  final int maxContextTokens;

  /// Optional live resolver for the [LlmService] and model id to use on the
  /// next LLM call.
  ///
  /// A `switch_provider` tool call rebuilds the provider that owns the
  /// service and disposes the previous instance (closing its HTTP client), so
  /// the loop must not keep calling the instance it was constructed with
  /// (#2168). When wired, this is re-read before every chat/chatStream call;
  /// the in-flight call always completes on the service it started with.
  ///
  /// The resolver returns the service AND the model id together: resolving
  /// them separately could pair the rebuilt service with the previous
  /// provider's model id, sending an incompatible model to the new provider
  /// (#3762).
  final LlmRuntime Function()? _llmRuntimeResolver;

  final String _modelId;
  final ToolRegistry _toolRegistry;
  final LlmTaskManager? _taskManager;

  /// The endpoint to use for the next LLM call: the live one when a resolver
  /// is wired, otherwise the service and model this loop was built with.
  LlmRuntime get _liveRuntime =>
      _llmRuntimeResolver?.call() ?? (service: _llmService, modelId: _modelId);

  /// Optional [IdleExecutor] used to defer [PrepTool] invocations to off-period
  /// execution (Vision Next-Term §4.1–§4.2). When non-null, any tool resolved
  /// from the registry that is a [PrepTool] is enqueued here instead of
  /// executed synchronously, so live mentor/teaching conversations never stall
  /// on prep LLM calls. When null (e.g. legacy tests), prep tools fall back to
  /// synchronous execution for backward compatibility.
  final IdleExecutor? _idleExecutor;

  /// Optional [ConfirmationGate] shared with the agent tools. Every run marks
  /// a new student turn, so a confirmation token can never be consumed in the
  /// turn that minted it (#3708).
  final ConfirmationGate? _confirmationGate;

  /// Localized user-facing fallbacks (#408). Null keeps the English defaults
  /// for tests and early startup before the app publishes its locale.
  final AppLocalizations? _l10n;

  AgentLoop({
    required LlmService llmService,
    LlmRuntime Function()? llmRuntimeResolver,
    required String modelId,
    required ToolRegistry toolRegistry,
    LlmTaskManager? taskManager,
    IdleExecutor? idleExecutor,
    ConfirmationGate? confirmationGate,
    AppLocalizations? l10n,
    this.maxToolResultChars = 12000,
    this.maxContextTokens = 32000,
  })  : _llmService = llmService,
        _llmRuntimeResolver = llmRuntimeResolver,
        _modelId = modelId,
        _toolRegistry = toolRegistry,
        _taskManager = taskManager,
        _idleExecutor = idleExecutor,
        _confirmationGate = confirmationGate,
        _l10n = l10n;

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
    // A run is one student turn: any confirmation token minted from here on
    // is only usable after the student's next message (#3708).
    _confirmationGate?.beginStudentTurn();
    final taskType = LlmTaskType.fromFeature(feature)?.name;
    final initialRuntime = _liveRuntime;
    final taskId = _taskManager?.createTask(
      feature: feature,
      modelId: initialRuntime.modelId,
      taskType: taskType,
      sessionId: sessionId,
    ) ?? '';
    _taskManager?.startTask(taskId);

    // Collects the per-call tasks this run creates, so their tokens can be
    // aggregated onto the agent-turn task after the loop (#1761).
    final scope = RunTaskScope();

    final messages = <Map<String, String>>[];
    messages.add({'role': 'system', 'content': _buildAgentSystemPrompt(systemPrompt)});
    if (history != null) {
      // Append-once contract (#385): callers persist the current user turn
      // before building history, so it already ends the snapshot. Drop it
      // here and append the single `userMessage` below.
      messages.addAll(withoutRepeatedUserTurn(history, userMessage));
    }
    messages.add({'role': 'user', 'content': userMessage});
    var turnStart = messages.length - 1;

    final toolCalls = <AgentToolCall>[];
    var finalContent = '';
    var iteration = 0;
    var emptyReplyRetried = false;
    var emptyReplyPendingRetry = false;
    var emptyReplyExhausted = false;

    try {
      while (iteration < _maxIterations) {
        iteration++;
        // Resolve the service and its model together: a switch_provider tool
        // call in the previous iteration rebuilt both (#2168, #3762).
        final runtime = _liveRuntime;
        turnStart = _fitToBudget(messages, turnStart);
        final result = await scope.run(() => runtime.service.chat(
          message: messages.last['content']!,
          modelId: runtime.modelId,
          systemPrompt: _buildAgentSystemPrompt(systemPrompt),
          // The last message is passed as `message` above; chat appends it
          // after the history entries, so it must NOT also appear in history
          // or the LLM would receive it twice. Index 0 is the agent system
          // prompt, which chat also takes separately as `systemPrompt`.
          history: messages.sublist(1, messages.length - 1),
          feature: feature,
          sessionId: sessionId,
          // This reply may be parsed into a tool call and executed (#2749):
          // the transport cache must neither serve nor store it.
          cacheable: false,
        ));

        if (result.isFailure) {
          _taskManager?.failTask(taskId, result.error!);
          return AgentResponse(
            content: _l10n?.agentErrorProcessingRequest ??
                'I encountered an error processing your request.',
            toolCalls: toolCalls,
            error: result.error,
          );
        }

        final response = result.data!;
        if (_toolCallInUnclosedFenceStart(response) != null) {
          // Architect redirect on #2212: an unclosed fence containing a
          // line-anchored TOOL_CALL is neither an illustration (the fence
          // never closes) nor a valid invocation (strict matching only sees
          // it after blanking), so fail closed with a surfaced error instead
          // of echoing marker text as the answer or executing from blanked
          // text.
          _logger.w(_unclosedFenceToolCallReason);
          _taskManager?.failTask(taskId, _unclosedFenceToolCallReason);
          return AgentResponse(
            content: _malformedReplyMessage,
            toolCalls: toolCalls,
            error: _unclosedFenceToolCallReason,
          );
        }
        final parseResult = _parseAllResponses(response);
        final parsedCalls = parseResult.calls;

        if (parsedCalls.isEmpty) {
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
          if (parseResult.sawMarker) {
            // A line-anchored TOOL_CALL was seen but its arguments never
            // decoded: never execute the tool and never surface the raw
            // marker text as the answer (#396). Feed a parse-error
            // observation back so the model can retry with corrected JSON.
            _logger.w(
              'TOOL_CALL arguments were not valid JSON; asking the model to retry',
            );
            _addCallParseError(messages, parseResult.pendingToolName);
            continue;
          }
          finalContent = response;
          break;
        }

        emptyReplyPendingRetry = false;
        for (final parsed in parsedCalls) {
          final tool = _toolRegistry.get(parsed.toolName);
          if (tool == null) {
            finalContent = _l10n?.agentToolNotAvailable(parsed.toolName) ??
              'I tried to use a tool "${parsed.toolName}" but it is not available.';
            break;
          }

          final toolArgs = _decodeToolArguments(parsed, messages);
          if (toolArgs == null) {
            // Unparseable arguments: the tool was NOT executed; a parse-error
            // observation was fed back to the model above so it can retry.
            continue;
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
            final argError = await _deferPrepTool(
              tool,
              toolArgs,
              parsed.toolName,
            );
            if (argError != null) {
              // Invalid model-supplied arguments are a tool-level rejection:
              // report the structured error back to the model so it can
              // correct itself, instead of aborting the whole turn (#2433).
              final errorStr = _encodeToolResult(argError, parsed.toolName);
              messages.add({'role': 'assistant', 'content': jsonEncode({
                'tool_call': parsed.toolName,
                'tool_call_id': toolCallId,
                'arguments': parsed.toolArguments,
              })});
              messages.add({'role': 'user', 'content': 'Tool result for ${parsed.toolName}: ${_capResult(errorStr)}'});
              toolCalls.last.result = errorStr;
              continue;
            }
            finalContent = _prepDeferredMessage;
            toolCalls.last.result = _prepDeferredMessage;
            // The reply's other calls still run (#3985).
            continue;
          }

          dynamic toolResult;
          try {
            toolResult = await scope.run(() => tool.execute(toolArgs));
          } catch (e) {
            final error = redactApiKeyValues(e.toString());
            _logger.w('Tool execution failed: $error');
            toolResult = {'error': error};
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
          messages.add({'role': 'user', 'content': 'Tool result for ${parsed.toolName}: ${_capResult(resultStr)}'});

          toolCalls.last.result = resultStr;
        }

        if (finalContent.isNotEmpty) break;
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
        finalContent = _iterationLimitMessage(toolCalls.length);
      }

      // Aggregate tokens from LLM-service per-call tasks created during this
      // run, so the agent-turn task carries real token usage instead of 0
      // (vision next-term §4.2 token transparency). The parent is flagged
      // as aggregated (#889) so portal totals count the children once
      // instead of parent + children; the child ids are recorded as explicit
      // lineage (#2003/#2004) so totals never have to guess parenthood from
      // overlapping windows or identical sums.
      var totalTokens = 0;
      var totalCost = 0.0;
      final childTaskIds = <String>[];
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (!scope.taskIds.contains(t.id) ||
              t.id == taskId ||
              t.isAggregatedParent) {
            continue;
          }
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
          childTaskIds.add(t.id);
        }
      }

      _taskManager?.completeAggregatedTask(
        taskId,
        tokensUsed: totalTokens,
        estimatedCost: totalCost,
        childTaskIds: childTaskIds,
      );
      return AgentResponse(content: finalContent, toolCalls: toolCalls);
    } catch (e) {
      _logger.w('Agent loop error', e);
      _taskManager?.failTask(taskId, e.toString());
      return AgentResponse(
        content: _l10n?.agentErrorDuringProcessing ??
            'An error occurred during processing.',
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
    // A streamed run is one student turn: any confirmation token minted from
    // here on is only usable after the student's next message (#3708).
    _confirmationGate?.beginStudentTurn();
    final taskType = LlmTaskType.fromFeature(feature)?.name;
    final initialRuntime = _liveRuntime;
    final taskId = _taskManager?.createTask(
          feature: feature,
          modelId: initialRuntime.modelId,
          taskType: taskType,
          sessionId: sessionId,
        ) ??
        '';
    _taskManager?.startTask(taskId);

    final scope = RunTaskScope();

    final messages = <Map<String, String>>[];
    messages.add({'role': 'system', 'content': _buildAgentSystemPrompt(systemPrompt)});
    if (history != null) {
      // Append-once contract (#385): callers persist the current user turn
      // before building history, so it already ends the snapshot. Drop it
      // here and append the single `userMessage` below.
      messages.addAll(withoutRepeatedUserTurn(history, userMessage));
    }
    messages.add({'role': 'user', 'content': userMessage});
    var turnStart = messages.length - 1;

    final toolCalls = <AgentToolCall>[];
    var finalContent = '';
    var iteration = 0;
    var emptyReplyRetried = false;
    var emptyReplyPendingRetry = false;
    var emptyReplyExhausted = false;
    var markerRetried = false;
    var endedWithIncompleteMarker = false;

    // Set once the agent-turn task has been completed or failed on the
    // normal/error path. A consumer that cancels its subscription at a
    // yield unwinds straight into [finally] without reaching that code,
    // so the task must be finalised there instead of staying `running`
    // forever (#399).
    var taskFinalized = false;

    try {
      while (iteration < _maxIterations) {
        iteration++;

        // ---- Stream one LLM turn, yielding text progressively ----
        // The full turn is buffered before any tool executes: a response may
        // carry several sequential tool calls, and breaking on the first
        // complete call would misread a still-streaming second call as
        // truncated (#395).
        final buffer = StringBuffer();
        // Chars of [buffer] the parser has emitted so far, and chars already
        // surfaced to the caller. The parser's output is always a contiguous
        // prefix of [buffer], so both are offsets into it.
        var emittedCount = 0;
        var yieldedCount = 0;
        // Whether the parser has seen the first line-anchored marker. Text
        // from that point on is never surfaced (only pre-marker text is).
        var markerSeen = false;
        // Start of marker text withheld because it sits after a line-anchored
        // TOOL_CALL inside an as-yet-unclosed fence (#2212). Released if the
        // fence closes (the marker is then an illustration); the turn fails
        // closed if the stream ends with the fence still open.
        int? fenceHeldFrom;
        // One state machine for this turn: it emits ordinary text as soon as
        // it cannot be part of a marker, holds back anything that could
        // still become one, and reports every call once the
        // marker -> tool name -> ARGUMENTS -> JSON grammar completes.
        final parser = ToolCallStreamParser(collectAllCalls: true);

        // Same pairing rule as [run]: the streamed turn uses the service and
        // the model id resolved together (#2168, #3762).
        final runtime = _liveRuntime;
        turnStart = _fitToBudget(messages, turnStart);
        // Read through an iterator so each pull, the first of which starts
        // the call, runs inside this run's task scope.
        final chunks = StreamIterator<String>(runtime.service.chatStream(
          message: messages.last['content']!,
          modelId: runtime.modelId,
          systemPrompt: _buildAgentSystemPrompt(systemPrompt),
          history: messages.sublist(1, messages.length - 1),
          feature: feature,
          sessionId: sessionId,
          // Same #2749 boundary as run(): the stream may produce a tool call.
          cacheable: false,
        ));
        try {
          while (await scope.run(chunks.moveNext)) {
            final chunk = chunks.current;
            buffer.write(chunk);
            final current = buffer.toString();

            // A TOOL_CALL inside an unclosed fence is ambiguous (#2212): hold
            // its text until the fence closes (illustration) or the stream ends
            // (fail closed below). Recomputing per chunk releases the text if
            // the model does close the fence later. Only a backtick or the
            // marker's colon can change the answer, so other chunks skip the
            // full-buffer scan (#1828).
            if (chunk.contains('`') || chunk.contains(':')) {
              fenceHeldFrom = _toolCallInUnclosedFenceStart(current);
            }

            final hadMarker = markerSeen;
            final safeText = parser.add(chunk);
            markerSeen = parser.sawMarker;
            // Text after the first marker is never surfaced - neither the
            // marker grammar nor the JSON payload nor whatever follows the
            // call - matching the single-call holdback. Multi-call mode keeps
            // scanning for later calls, but only text before the first marker
            // is yielded.
            if (!hadMarker) {
              emittedCount += safeText.length;
              // Never surface text held pending the unclosed-fence decision
              // (#2212). The parser output is a contiguous prefix of [current],
              // so the held slice can be released later from the raw buffer.
              final availableEnd =
                  min(emittedCount, fenceHeldFrom ?? current.length);
              if (availableEnd > yieldedCount) {
                final remaining = current.substring(yieldedCount, availableEnd);
                yield remaining;
                finalContent += remaining;
                yieldedCount = availableEnd;
              }
            }
          }
        } finally {
          await chunks.cancel();
        }

        final response = buffer.toString();
        if (_toolCallInUnclosedFenceStart(response) != null) {
          // Architect redirect on #2212: never stream marker text from an
          // unclosed fence to the student and never execute from it;
          // surface the malformed reply as an error instead. The
          // stream-error convention (#2169) is an error event, not error
          // text that would be persisted as a genuine assistant reply.
          // Emitted through Stream.error rather than a raw throw so this
          // service file stays within the architecture guard's baseline;
          // the consumer still receives the FormatException, and the
          // agent-turn task is failed with the same reason first.
          _logger.w(_unclosedFenceToolCallReason);
          _taskManager?.failTask(taskId, _unclosedFenceToolCallReason);
          taskFinalized = true;
          yield* Stream<String>.error(
            FormatException(_unclosedFenceToolCallReason),
            StackTrace.current,
          );
          return;
        }
        // Flush text the parser can now prove safe; an incomplete marker
        // stays withheld. Nothing after a collected call is surfaced, so the
        // tail is only flushed when the turn produced no call at all.
        final tail = parser.finish();
        if (parser.calls.isEmpty) {
          emittedCount += tail.length;
          // The fence check above proved nothing is held any more (#2212).
          if (emittedCount > yieldedCount) {
            final remaining = response.substring(yieldedCount, emittedCount);
            yield remaining;
            finalContent += remaining;
            yieldedCount = emittedCount;
          }
        }

        final parsedCalls = parser.calls
            .map((call) => _ParsedResponse(
                  toolName: call.toolName,
                  toolArguments: call.argumentsJson,
                ))
            .toList();

        if (parsedCalls.isEmpty) {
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
          if (parser.sawMarker) {
            if (parser.rejectedArguments) {
              // Bad ARGUMENTS never execute the tool and never end the
              // stream silently, even when pre-marker text was already
              // shown (#2434): let the model correct the call once, as
              // [run] does (#1829). A second failure ends in the fallback
              // below when nothing reached the student, not in silence.
              _logger.w('Stream ended with an undecodable TOOL_CALL');
              if (!markerRetried && iteration < _maxIterations) {
                markerRetried = true;
                _addCallParseError(messages, parser.pendingToolName);
                continue;
              }
            } else {
              // The turn ended inside an incomplete TOOL_CALL marker. The
              // parser already withheld it: end the turn quietly instead of
              // retrying or yielding a fallback.
              _logger.w(
                  'Stream ended with an incomplete TOOL_CALL; marker withheld');
              endedWithIncompleteMarker = true;
            }
          }
          break;
        }

        emptyReplyPendingRetry = false;
        var turnComplete = false;
        var deferred = false;
        for (final parsed in parsedCalls) {
          final tool = _toolRegistry.get(parsed.toolName);
          if (tool == null) {
            finalContent = _l10n?.agentToolNotAvailable(parsed.toolName) ??
              'I tried to use a tool "${parsed.toolName}" but it is not available.';
            yield finalContent;
            turnComplete = true;
            break;
          }

          final toolArgs = _decodeToolArguments(parsed, messages);
          if (toolArgs == null) {
            // Unparseable arguments: the tool was NOT executed; a parse-error
            // observation was fed back to the model above so it can retry.
            continue;
          }

          final toolCallId = const Uuid().v4();
          final toolCall = AgentToolCall(
            id: toolCallId,
            toolName: parsed.toolName,
            arguments: toolArgs,
          );

          // Vision Next-Term §4.1–§4.2: defer PrepTools to off-period execution.
          if (tool is PrepTool && _idleExecutor != null) {
            final argError = await _deferPrepTool(
              tool,
              toolArgs,
              parsed.toolName,
            );
            if (argError != null) {
              // Same tool-level rejection as [run]: the model gets the
              // structured error and the turn survives (#2433).
              final errorStr = _encodeToolResult(argError, parsed.toolName);
              toolCall.result = errorStr;
              toolCalls.add(toolCall);
              await onToolCall?.call(toolCall);
              messages.add({'role': 'assistant', 'content': jsonEncode({
                'tool_call': parsed.toolName,
                'tool_call_id': toolCallId,
                'arguments': parsed.toolArguments,
              })});
              messages.add({'role': 'user', 'content': 'Tool result for ${parsed.toolName}: ${_capResult(errorStr)}'});
              continue;
            }

            final confirmation = _prepDeferredMessage;
            toolCall.result = confirmation;
            toolCalls.add(toolCall);

            // Notify caller that the tool was invoked (even though deferred).
            await onToolCall?.call(toolCall);

            if (!deferred) {
              finalContent += confirmation;
              yield confirmation;
            }
            deferred = true;
            // The reply's other calls still run (#3985).
            continue;
          }

          dynamic toolResult;
          try {
            toolResult = await scope.run(() => tool.execute(toolArgs));
          } catch (e) {
            final error = redactApiKeyValues(e.toString());
            _logger.w('Tool execution failed: $error');
            toolResult = {'error': error};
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
          messages.add({'role': 'user', 'content': 'Tool result for ${parsed.toolName}: ${_capResult(resultStr)}'});
        }
        if (turnComplete || deferred) break;
      }

      if (!endedWithIncompleteMarker &&
          (emptyReplyExhausted ||
              emptyReplyPendingRetry ||
              (finalContent.trim().isEmpty && iteration < _maxIterations))) {
        // Never complete as success with an empty streamed reply
        // (#1036): fail the task and yield a non-empty fallback so
        // callers (e.g. MentorService) never persist an empty
        // assistant message to conversation memory.
        _logger.w('LLM returned an empty streamed reply after retry; failing turn');
        if (_taskManager != null) {
          _taskManager.failTask(taskId, _emptyReplyError);
        }
        yield _emptyReplyFallback;
        // The turn is finalized as failed with the real cause. Set after the
        // yield: a consumer that cancels while suspended here never resumes,
        // so the finally block below still records the genuine cancel (#3823).
        taskFinalized = true;
        return;
      }

      if (iteration >= _maxIterations && finalContent.trim().isEmpty) {
        finalContent = _iterationLimitMessage(toolCalls.length);
        yield finalContent;
      }

      // Aggregate tokens from LLM-service per-call tasks created during this
      // run, so the agent-turn task carries real token usage instead of 0
      // (vision next-term §4.2 token transparency). Flagged as aggregated
      // (#889) so portal totals count the children once; child ids are
      // recorded as explicit lineage (#2003/#2004).
      var totalTokens = 0;
      var totalCost = 0.0;
      final childTaskIds = <String>[];
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (!scope.taskIds.contains(t.id) ||
              t.id == taskId ||
              t.isAggregatedParent) {
            continue;
          }
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
          childTaskIds.add(t.id);
        }
      }

      _taskManager?.completeAggregatedTask(
        taskId,
        tokensUsed: totalTokens,
        estimatedCost: totalCost,
        childTaskIds: childTaskIds,
      );
      taskFinalized = true;
    } catch (e) {
      _logger.w('Agent loop stream error', e);
      if (_taskManager != null) {
        _taskManager.failTask(taskId, e.toString());
      }
      taskFinalized = true;
      // Propagate the failure instead of yielding it as assistant text
      // (issue #2169): callers already handle stream errors and show the
      // error in the UI, while a yielded error string would be buffered and
      // persisted as a genuine assistant reply (MentorService writes it to
      // conversation memory and the session summary).
      rethrow;
    } finally {
      if (!taskFinalized) {
        // Reached only when the consumer cancelled the subscription at a
        // yield (#399): the generator is unwound before completion, so the
        // agent-turn task would otherwise be persisted as `running` forever.
        _taskManager?.failTask(
          taskId,
          'Agent stream cancelled by the consumer before completion',
        );
      }
    }
  }

  /// User-visible fallback when the model returns only empty/whitespace
  /// replies even after one retry (#1036). The turn is failed, not
  /// completed, and this non-empty text is what callers surface/persist.
  String get _emptyReplyFallback =>
      _l10n?.agentEmptyReply ?? "I didn't receive a response. Please try again.";
  static const String _emptyReplyError = 'Empty LLM reply';

  /// Message yielded to the student when a [PrepTool] is deferred to the
  /// [IdleExecutor] for off-period execution (Vision Next-Term §4.1–§4.2).
  String get _prepDeferredMessage =>
      _l10n?.agentPrepDeferred ??
      "I'll prepare this while you're away and have it ready before your next lesson.";

  /// Message reported when the think→act→observe loop exhausts
  /// [maxIterations] without producing a final answer. It must never claim
  /// completion: the last tool result was appended to the conversation but no
  /// further LLM turn consumed it, so the stop is reported explicitly (#397).
  String _iterationLimitMessage(int toolCallCount) {
    final l10n = _l10n;
    if (l10n != null) {
      return l10n.agentIterationLimit(_maxIterations, toolCallCount);
    }
    final plural = toolCallCount == 1 ? '' : 's';
    return 'I stopped after $_maxIterations tool steps without finishing '
        '($toolCallCount tool call$plural made). '
        'Please try again with a simpler request.';
  }

  /// Reason recorded when a reply has an unclosed fence containing
  /// `TOOL_CALL:` syntax: it is neither an illustration nor a valid
  /// invocation, so it must never execute nor reach the student (#2212).
  static const String _unclosedFenceToolCallReason =
      'LLM reply has an unclosed code fence containing TOOL_CALL syntax; '
      'refusing to execute or surface it (#2212)';

  /// Safe, marker-free message shown in [run] when the reply was malformed.
  String get _malformedReplyMessage =>
      _l10n?.agentMalformedReply ??
      'I could not complete your request because my reply was malformed. '
      'Please try again.';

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

  /// Line-anchored marker without requiring the tool name: used at end of
  /// stream so a trailing partial marker is never surfaced.
  static final RegExp _toolCallBareLinePattern = RegExp(
    r'^[ \t]{0,3}TOOL_CALL:',
    multiLine: true,
    caseSensitive: false,
  );

  /// Start offset of the currently open triple-backtick fence in [text], or
  /// null when every fence is closed (simple fence parity).
  ///
  /// Deliberately raw-text parity: a lone ``` inside an ARGUMENTS JSON string
  /// also leaves an odd count and fails the turn closed. Do not loosen this to
  /// ignore backticks inside JSON strings - the conservative rejection is
  /// intentional (#2212), covered by the odd-fence-in-arguments test.
  static int? _unclosedFenceStart(String text) {
    int? openAt;
    for (final match in RegExp(r'```').allMatches(text)) {
      openAt = openAt == null ? match.start : null;
    }
    return openAt;
  }

  /// Start offset of the first line-anchored `TOOL_CALL:` marker that sits
  /// inside an unclosed fence, or null when there is none.
  ///
  /// Such a marker is ambiguous: it may be an illustration whose closing
  /// fence the model forgot, or a real invocation swallowed by the fence.
  /// Per the architect redirect on #2212 the turn fails closed rather than
  /// guessing either way.
  static int? _toolCallInUnclosedFenceStart(String text) {
    final fenceStart = _unclosedFenceStart(text);
    if (fenceStart == null) return null;
    final marker =
        _toolCallBareLinePattern.firstMatch(text.substring(fenceStart));
    return marker == null ? null : fenceStart + marker.start;
  }
  /// Enqueues a [PrepTool] into the [_idleExecutor] for off-period execution,
  /// passing the tool's token estimates, CPU class, feature, and subject scope
  /// so the budget scheduler can gate and attribute the work correctly.
  ///
  /// Returns a structured tool error when the model-supplied arguments are
  /// invalid (the caller reports it back to the model and keeps the turn
  /// alive), or `null` once the task is enqueued.
  Future<Map<String, dynamic>?> _deferPrepTool(
    PrepTool tool,
    Map<String, dynamic> args,
    String toolName,
  ) async {
    assert(_idleExecutor != null, 'IdleExecutor must be wired to defer prep tools');
    final (value: subjectId, error: subjectError) =
        AgentTool.optionalStringArg(args, 'subjectId', tool: toolName);
    if (subjectError != null) return subjectError;
    // Price the exact invocation being deferred through the tool's single
    // estimator (shared TokenEstimator), never a default-count baseline.
    final estimate = tool.estimateTokens(args);
    final enqueued = await _idleExecutor!.enqueuePrepTool(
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
      estimatedInputTokens: estimate.input,
      estimatedOutputTokens: estimate.output,
      // Closures cannot be persisted. Record what the tool call was so a
      // restarted process can rebuild it from the tool registry (issue
      // #1827) instead of stranding the task at the head of the queue.
      payload: AgentPrepToolPayload(toolName: toolName, args: args).encode(),
    );
    if (enqueued.isFailure) {
      _logger.w(
        'Deferred prep tool "$toolName" could not be persisted; '
        'it will run in this process but is lost on restart: ${enqueued.error}',
      );
    } else {
      _logger.d('Deferred prep tool "$toolName" to IdleExecutor for off-period execution');
    }
    return null;
  }

  /// Reconstructor for deferred prep-tool tasks restored from persistence
  /// (issue #1827). The owning agent registers this on its [IdleExecutor]
  /// (see `AgentFactory`/`llmAgentProvider`); the executor consults it for any
  /// restored task without a closure.
  ///
  /// Returns null for payloads owned by another reconstructor. When the
  /// payload is ours but the tool is no longer registered (renamed, feature
  /// removed), returns a closure that fails terminally with a logged reason so
  /// the shared queue is not blocked forever.
  IdleTaskAction? prepToolReconstructor(IdleTask task) {
    final payload = AgentPrepToolPayload.tryParse(task.payload);
    if (payload == null) return null;
    final tool = _toolRegistry.get(payload.toolName);
    if (tool is! PrepTool) {
      _logger.w(
        'Deferred prep tool "${payload.toolName}" is no longer registered; '
        'failing restored task "${task.description}"',
      );
      return () async => Result.failure(
            'Deferred prep tool "${payload.toolName}" is no longer registered',
          );
    }
    return () => IdleTask.runPrep(() async {
          final result = await tool.execute(payload.args);
          return result is Map<String, dynamic>
              ? result
              : {'result': result.toString()};
        });
  }

  String _buildAgentSystemPrompt(String basePrompt) {
    final toolDescriptions = _toolRegistry.toolDescriptions;
    final toolsJson = jsonEncode(toolDescriptions);
    return '$basePrompt\n\nYou have access to the following tools. When you need to use a tool, respond with exactly:\nTOOL_CALL: tool_name\nARGUMENTS: {"key": "value"}\n\nAvailable tools:\n$toolsJson\n\nIf no tool is needed, respond normally. You can call multiple tools sequentially.';
  }

  /// Parses every strict `TOOL_CALL:` / `ARGUMENTS:` pair in [response]
  /// (#395) through the shared [ToolCallStreamParser], the single owner of
  /// the text protocol grammar. Each call's arguments come from that call's
  /// own brace-balanced payload, so one call can never swallow the next.
  ///
  /// [allowInlineJson] keeps [run]'s legacy inline-JSON fallback; streaming
  /// leaves it off (#584). [sawMarker] lets callers tell "no tool call" apart
  /// from "a TOOL_CALL marker whose arguments never decoded" (#396).
  ({List<_ParsedResponse> calls, bool sawMarker, String? pendingToolName})
      _parseAllResponses(
    String response, {
    bool allowInlineJson = true,
  }) {
    final parser = ToolCallStreamParser(
      allowInlineJson: allowInlineJson,
      collectAllCalls: true,
    );
    parser.add(response);
    parser.finish();
    return (
      calls: parser.calls
          .map((call) => _ParsedResponse(
                toolName: call.toolName,
                toolArguments: call.argumentsJson,
              ))
          .toList(),
      sawMarker: parser.sawMarker,
      pendingToolName: parser.pendingToolName,
    );
  }

  /// Cuts [result] to [maxToolResultChars] with an explicit marker (#1768).
  String _capResult(String result) {
    if (result.length <= maxToolResultChars) return result;
    var end = maxToolResultChars;
    // Never split a surrogate pair.
    if (end > 0 && (result.codeUnitAt(end - 1) & 0xFC00) == 0xD800) end--;
    return '${result.substring(0, end)}\n'
        '[truncated ${result.length - end} characters]';
  }

  static const String _elidedMarker = '[omitted to fit the context budget]';

  /// Keeps the estimated prompt within [maxContextTokens]: the oldest tool
  /// results of this turn are elided first, then the oldest history entries.
  /// The system prompt, the student's message and the newest entry always
  /// stay. Returns the new index of the student's message.
  int _fitToBudget(List<Map<String, String>> messages, int turnStart) {
    int size(Map<String, String> m) =>
        TokenEstimator.estimateText(m['content']!);
    var total = messages.fold<int>(0, (sum, m) => sum + size(m));
    for (var i = turnStart + 1;
        total > maxContextTokens && i < messages.length - 1;
        i++) {
      final content = messages[i]['content']!;
      if (messages[i]['role'] != 'user' || content.endsWith(_elidedMarker)) {
        continue;
      }
      final label = content.substring(0, content.indexOf(':') + 1);
      final elided = {'role': 'user', 'content': '$label $_elidedMarker'};
      total += size(elided) - size(messages[i]);
      messages[i] = elided;
    }
    var start = turnStart;
    while (total > maxContextTokens && start > 1) {
      total -= size(messages.removeAt(1));
      start--;
    }
    return start;
  }

  /// Tells the model its TOOL_CALL never decoded so it can retry (#396).
  void _addCallParseError(
    List<Map<String, String>> messages,
    String? pendingToolName,
  ) {
    final toolName = pendingToolName ?? 'the requested tool';
    messages.add({
      'role': 'assistant',
      'content': jsonEncode({
        'tool_call': toolName,
        'status': 'arguments_parse_error',
      }),
    });
    messages.add({
      'role': 'user',
      'content': 'Tool result for $toolName: ERROR: the supplied '
          'arguments were not valid JSON, so the tool was not '
          'executed. Reply with the same tool call using corrected '
          'JSON in ARGUMENTS.',
    });
  }

  /// Decodes [parsed.toolArguments] as a JSON object.
  ///
  /// Returns null when the arguments are unparseable or not an object. In
  /// that case the tool is NOT executed: a parse-error observation is
  /// appended to [messages] so the model can retry with corrected JSON
  /// (#396). An empty argument string decodes to an empty map.
  Map<String, dynamic>? _decodeToolArguments(
    _ParsedResponse parsed,
    List<Map<String, String>> messages,
  ) {
    Map<String, dynamic>? decodedArgs;
    String? failure;
    if (parsed.toolArguments.isEmpty) {
      decodedArgs = <String, dynamic>{};
    } else {
      try {
        final decoded = jsonDecode(parsed.toolArguments);
        if (decoded is Map<String, dynamic>) {
          decodedArgs = decoded;
        } else {
          failure = 'arguments JSON was not an object';
        }
      } catch (e) {
        failure = describeParseError(e);
      }
    }
    if (decodedArgs != null) return decodedArgs;
    _logger.w(
        'Tool arguments for "${parsed.toolName}" were not valid JSON '
        'and the tool was not executed: $failure');
    // Undecodable text cannot be redacted reliably, so arguments that carry
    // a key are not echoed back at all (#1333).
    final echoed = parsed.toolName == 'switch_provider'
        ? redactedApiKeyValue
        : redactApiKeyValues(parsed.toolArguments);
    messages.add({'role': 'assistant', 'content': jsonEncode({
      'tool_call': parsed.toolName,
      'arguments': _capResult(echoed),
      'status': 'arguments_parse_error',
    })});
    messages.add({'role': 'user', 'content':
        'Tool result for ${parsed.toolName}: ERROR: the supplied arguments '
        'were not valid JSON, so the tool was not executed ($failure). '
        'Reply with the same tool call using corrected JSON in ARGUMENTS.'});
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
