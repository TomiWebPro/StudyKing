# AgentLoop sends the current message to the LLM twice and drops the oldest history entry
Status: claimed by opencode-agent at 2026-10-13T21:42:40Z
## Severity
Medium — duplicate context wastes tokens and can confuse models in multi-turn
tool-call loops; oldest history message silently lost

## Affected area
`lib/core/services/llm_agent/agent_loop.dart:52-57`

## Description
`messages` is built as `[system, ...history, user]` (`:38-43`). Every loop
iteration calls:

```dart
_llmService.chat(
  message: messages.last['content']!,
  history: messages.sublist(1),
  ...
)
```

`messages.sublist(1)` starts at index 1, so `history` **includes** the last
message (the current user message / tool result) — which is also passed as
`message`. In `LlmService._buildMessages` (`llm_chat_service.dart:474-491`)
all `history` entries are added and then `message` is appended again, so the
current message reaches the LLM twice per iteration. Conversely `sublist(1)`
also drops `messages[0]`, which is the agent system prompt — benign here only
because `chat` takes `systemPrompt` separately.

After tool calls, the same duplication applies to the tool-result message: the
tool result is both the last history entry and the `message` argument of the
next iteration.

## Steps to reproduce
1. Run any agent task that triggers at least one tool call
   (`lib/features/mentor` tools, `llmAgentProvider`).
2. Inspect the request the LLM receives (or the fake in
   `test/core/services/llm_agent/agent_loop_test.dart`, which records
   `history` per call — `historyCalls[1].last` is the tool-result message,
   proving it is inside `history`).

**Expected vs Actual**

- **Expected:** `history: messages.sublist(1, messages.length - 1)` — the last
  message is passed only as `message`.
- **Actual:** the last message appears twice in the LLM request; the first
  history entry is dropped from `history`.

## Code analysis
- `lib/core/services/llm_agent/agent_loop.dart:52-57` — the duplicated call.
- `lib/core/services/llm/llm_chat_service.dart:474-491` — `_buildMessages`
  appends `message` after all `history` entries.

## Suggested approach
Change to `history: messages.sublist(1, messages.length - 1)` and update
`agent_loop_test.dart` (its fake records only `history`; it should also record
`message` and assert the tool result arrives exactly once, as `message`).
