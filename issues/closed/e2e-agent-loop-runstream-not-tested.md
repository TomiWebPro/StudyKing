# AgentLoop.runStream() streaming path not covered by fake-mode e2e tests

Status: claimed by oc at 2026-10-20T07:54:45Z
## Vision ref

`docs/vision_next_term.md` §2.1 (E2E rigour with ailab grant model):
> "Fake mode (default CI): deterministic fakes that still exercise the
> `AgentLoop` parser (`TOOL_CALL:`/`ARGUMENTS:`), including malformed-tool,
> unknown-tool, and multi-step sequences."

`docs/vision_next_term.md` §2.1 (Acceptance criteria):
> "`flutter test test/integration/` passes offline (fake mode) with zero keys."
> "Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e
> trace proving it is reachable from a realistic student utterance."

`docs/vision_next_term.md` §2.1 (Harness rules):
> "Flaky-network resilient: retry with backoff, timeout per step,
> `CHECK: PASS/FAIL` style verdict per scenario."

## Closeness

FRAGILE. The non-streaming `AgentLoop.run()` path is comprehensively tested in
`test/integration/agentic_e2e/agentic_e2e_test.dart` (15+ tests covering
single tool calls, multi-step sequences, malformed JSON arguments, unknown
tool names, tool execution errors, max-iterations guard, and task/token
metering). However, the streaming production path `AgentLoop.runStream()`
(`lib/core/services/llm_agent/agent_loop.dart:196-376`) — which is the method
actually invoked by `LlmAgent.chatStream()` (`llm_agent.dart:64`) and
`ConversationManager` (`conversation_manager.dart:442`) — has **no test
coverage whatsoever** in the fake-mode e2e suite.

`runStream()` has substantially different control flow from `run()`:
- It consumes `LlmService.chatStream()` (a `Stream<String>`) instead of
  `LlmService.chat()` (a `Future<Result<String>>`).
- It buffers chunks incrementally and must detect the `TOOL_CALL:` marker
  *mid-stream* — before the full `ARGUMENTS:` payload arrives.
- It yields human-readable text progressively *before* a tool call, then
  breaks to execute the tool.
- When the marker is seen but arguments are incomplete, it yields text up to
  the marker and *holds back* the rest — a partial-call detection path that
  exists only in the streaming variant.
- It suppresses all `TOOL_CALL:` / `ARGUMENTS:` syntax from yielded output so
  the UI never shows tool-call directives.
- It invokes the `onToolCall` callback for each executed tool.

Without testing `runStream()`, we cannot verify that the streaming path
correctly handles tool calls, malformed arguments, unknown tools, partial
call detection, or error recovery — all of which `run()` tests cover for the
non-streaming path. This means the production conversation path (mentor chat
and live teaching) is exercised in CI only via mock-HTTP integration tests,
not via the deterministic fake-mode TOOL_CALL parser tests that the vision
doc requires.

## Severity

Major — the streaming path is the **only** conversation code path used in
production (both mentor and teaching modes call `runStream()`). A regression
in chunk buffering, partial tool-call detection, or tool-call syntax
suppression would break live conversations silently — the student would see
raw `TOOL_CALL:` / `ARGUMENTS:` text in the chat UI, or the conversation
would stall waiting for complete arguments that never arrive. The fake-mode
suite is supposed to catch exactly these failure modes, but it only tests
`run()`, not `runStream()`.

## Affected area

- `lib/core/services/llm_agent/agent_loop.dart:196-376` — `runStream()` method
  (streaming think→act→observe loop)
- `lib/core/services/llm_agent/agent_loop.dart:250-289` — chunk buffering and
  partial `TOOL_CALL:` marker detection (streaming-specific logic)
- `lib/core/services/llm_agent/agent_loop.dart:294-344` — streaming tool
  execution, `onToolCall` callback, and text suppression
- `lib/core/services/llm_agent/llm_agent.dart:64` — production caller using
  `runStream()`
- `lib/features/teaching/services/conversation_manager.dart:442` — production
  caller using `runStream()`
- `test/integration/agentic_e2e/agentic_e2e_test.dart` — fake-mode suite that
  only tests `run()`, never `runStream()`

## Description

The existing `agentic_e2e_test.dart` tests `AgentLoop.run()` exclusively. It
covers the non-streaming think→act→observe cycle with deterministic fake
LLM responses containing `TOOL_CALL:` / `ARGUMENTS:` directives. The same
coverage does **not** extend to `AgentLoop.runStream()`, which is the method
used by every production conversation path:

- `MentorService` → `LlmAgent.chatStream()` → `agent_loop.dart:64` calls
  `runStream()`.
- `ConversationManager` (teaching mode) → `agent_loop.dart:442` calls
  `runStream()`.

The streaming variant introduces several code paths that have no test
coverage and could regress silently:

1. **Partial tool-call detection**: when the LLM stream contains `TOOL_CALL:
   some_tool` but the `ARGUMENTS:` JSON has not arrived yet, the buffer
   holds back text from the marker onward. If this logic breaks, the UI
   either shows raw tool-call syntax or never calls the tool.

2. **Text yielding before tool calls**: `runStream()` must yield text that
   appears *before* a `TOOL_CALL:` marker, then stop yielding once the marker
   is detected. `run()` does not have this progressive-yield logic.

3. **Tool-call syntax suppression**: `runStream()` must never yield
   `TOOL_CALL:` or `ARGUMENTS:` text to the caller. If this breaks, students
   see agent internal protocol in their chat.

4. **`onToolCall` callback**: the streaming path invokes an optional callback
   per tool call (used by `MentorService` to record system messages). This
   callback path is never tested.

5. **Multi-iteration streaming**: after the first tool call resolves, the
   loop streams a second LLM turn. The streaming buffer/iteration boundary
   is never tested.

## Student impact

A student chatting with the mentor or in a live lesson uses the streaming
path. If the streaming-specific logic regresses:
- The student sees raw `TOOL_CALL: create_plan\nARGUMENTS: {...}` text instead
  of a human-readable reply ("Your plan is ready!").
- The conversation stalls when a partial tool-call marker causes the loop to
  break early or continue indefinitely.
- The `onToolCall` callback fails to fire, so mentor context memory is not
  updated with tool results, leading to repetitive or incorrect responses.
- Tool-call suppression leaks protocol text into the chat UI, confusing the
  student about whether they are talking to an AI or reading a debug log.

## Steps to reproduce (real student journey)

1. Student opens mentor chat.
2. Student types: "I want to learn IB Physics in 60 days."
3. MentorService calls `LlmAgent.chatStream()` → `AgentLoop.runStream()`.
4. The LLM stream produces: `"I'll create your plan. TOOL_CALL: create_plan\nARGUMENTS: {"course": "IB Physics", ...}`.
5. The streaming code must:
   a. Yield "I'll create your plan." to the UI progressively.
   b. Detect the `TOOL_CALL:` marker mid-stream and hold back the rest.
   c. Execute `create_plan` tool.
   d. NOT yield any `TOOL_CALL:` / `ARGUMENTS:` text to the UI.
   e. Continue with a second LLM turn for the final response.

This entire flow is untested.

## Expected per vision vs Actual

- **Expected** (Vision §2.1): The fake-mode e2e suite exercises the
  `AgentLoop` parser with deterministic `TOOL_CALL:` / `ARGUMENTS:`
  responses covering malformed-tool, unknown-tool, and multi-step sequences
  — for **both** `run()` and `runStream()`, since `runStream()` is the
  production conversation path. Token/cost through `LlmUsageMeter` +
  `LlmTaskManager` on every run.
- **Actual**: Only `run()` is tested. `runStream()` has zero fake-mode
  coverage. The streaming-specific logic for partial marker detection,
  progressive text yielding, tool-call syntax suppression, `onToolCall`
  callback, and multi-iteration streaming is all untested.

## Code analysis (file:line)

- `agent_loop.dart:196` — `runStream()` method starts here.
- `agent_loop.dart:250` — `final markerMatch = RegExp(r'TOOL_CALL:').firstMatch(current);` —
  partial marker detection (streaming-only logic).
- `agent_loop.dart:252-279` — partial vs. complete tool call handling: when
  `toolMatch != null && argsMatch != null` the tool executes; otherwise text
  up to the marker is yielded and the rest is held back.
- `agent_loop.dart:264,275,284` — `yield remaining` calls for progressive
  text streaming (streaming-only).
- `agent_loop.dart:294-344` — streaming tool execution with `onToolCall`
  callback.
- `agent_loop.dart:336` — `await onToolCall?.call(toolCall);` — callback
  never tested.
- `agent_loop.dart:346-348` — max-iterations fallback in streaming mode
  (`yield finalContent`).
- `agent_loop.dart:369-375` — streaming error handling (`yield` error
  message).
- `llm_agent.dart:64` — production caller: `return _loop.runStream(...)`.
- `conversation_manager.dart:442` — production caller:
  `return agentLoop.runStream(...)`.
- `agentic_e2e_test.dart:104` — `group('Agentic e2e - fake mode (offline)')`
  tests only `loop.run()`, never `loop.runStream()`.
- `fakes.dart:27` — `FakeAgentLlmService` overrides `chat()` but NOT
  `chatStream()`, so `runStream()` cannot be tested with the existing fake.

## Solidification criteria

1. `FakeAgentLlmService` (or a new `FakeStreamingAgentLlmService`) overrides
   `LlmService.chatStream()` to emit deterministic `Stream<String>` chunks
   containing `TOOL_CALL:` / `ARGUMENTS:` directives — including a
   partial-marker case where `TOOL_CALL: tool_name` arrives before
   `ARGUMENTS:` in a separate chunk.

2. Fake-mode e2e tests for `runStream()` covering:
   - **Single tool call**: text before marker is yielded, marker text is
     suppressed, tool executes, final response is yielded.
   - **Multi-step sequence**: two tool calls in sequence, text between them
     is yielded progressively, no `TOOL_CALL:` syntax leaks to caller.
   - **Malformed JSON arguments**: `ARGUMENTS: {this is not valid json}`
     degrades to empty args, tool still executes, no crash.
   - **Unknown tool name**: yields descriptive error text, no crash,
     no `TOOL_CALL:` syntax leaks.
   - **Partial marker detection**: `TOOL_CALL: tool_name` arrives in one
     chunk, `ARGUMENTS: {...}` in a later chunk — tool must not execute
     until arguments are complete.
   - **Max iterations guard**: 20 tool-call responses → loop stops after
     `AgentLoop.maxIterations`, final fallback message is yielded.
   - **`onToolCall` callback**: called exactly once per tool execution
     with correct `AgentToolCall` data.
   - **Token/task metering**: `LlmTaskManager` and `LlmUsageMeter` record
     the streaming run lifecycle (mirroring the `run()` tests).
