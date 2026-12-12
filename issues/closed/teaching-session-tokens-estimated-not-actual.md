# ConversationManager.totalTokensUsed uses chars/4 estimation instead of actual API token counts

Status: claimed by tomi@Automation:pid198330 at 2026-10-20T10:16:48Z
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task
> manager-like portal to view actively running inferencing task and for what
> purpose."

`docs/vision_next_term.md` §0 (Token principle):
> "Students must be able to see and steer where tokens go."

`agent_must_read.md` §89–96 (tracking):
> "The platform should track: … lesson completion, … adherence to planned
> study schedules."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category … over-budget warnings."

## Closeness

FRAGILE — the `ConversationManager` maintains a `totalTokensUsed` counter
(conversation_manager.dart:119) that is displayed to the student via
`TutorSession.totalTokensUsed` (tutor_session_model.dart:55) and
`Session.tutorMetadata.totalTokensUsed` (session_model.dart:11), but every
increment uses a crude `chars/4` heuristic instead of the actual token counts
returned by the LLM provider's API. The `LlmChatService` already captures
actual prompt/output token counts from OpenRouter, OpenAI, and Ollama
streaming responses (llm_chat_service.dart:845–851, 984–998, 1119–1133), yet
those counts never reach the per-session counter because:

1. The `onTokenUsage` callback (llm_chat_service.dart:31, 1146–1149) is defined
   in `LlmConfiguration` but is never wired to any caller — it is effectively
   dead code.
2. The streaming paths call `_recordCompletion` directly (recording on the
   global `LlmUsageMeter`) but do NOT invoke `onTokenUsage`.
3. `LlmUsageRecord` has no `sessionId`, so `ConversationManager` cannot look up
   the actual tokens for its session after the stream completes.

The global `LlmUsageMeter` aggregates are accurate (actual API counts are
recorded when the provider returns usage data); only the per-session display
number is estimated.

## Severity

Minor — per-session token display is inaccurate (chars/4 can be ±20–30% off
from real token counts), but aggregate spend tracking in the LLM Task Manager
is accurate. The gap degrades trust in the per-session dashboard without
breaking the core token-economy thesis.

## Affected area

- `lib/features/teaching/services/conversation_manager.dart:119` —
  `int totalTokensUsed = 0;` field declaration.
- `lib/features/teaching/services/conversation_manager.dart:223` —
  `totalTokensUsed += response.length ~/ 4;` (lesson-plan generation via
  non-streaming `chat`).
- `lib/features/teaching/services/conversation_manager.dart:354` —
  `totalTokensUsed += assistantContent.length ~/ 4;` (live `sendMessage`
  stream, fallback path).
- `lib/features/teaching/services/conversation_manager.dart:412` —
  `totalTokensUsed += assistantContent.length ~/ 4;` (image-analysis stream).
- `lib/features/teaching/services/conversation_manager.dart:700` —
  `totalTokensUsed += summary.length ~/ 4;` (post-lesson summary).
- `lib/features/teaching/services/conversation_manager.dart:727` —
  `totalTokensUsed: totalTokensUsed,` propagates the estimate to the
  `TutorSession`.
- `lib/core/data/models/session_model.dart:11` — `TutorMetadata.totalTokensUsed`
  receives the estimate via tutor_service.dart:459.
- `lib/core/services/llm/llm_chat_service.dart:31` —
  `final void Function(int inputTokens, int outputTokens, String model)?
  onTokenUsage;` — declared on `LlmConfiguration` but never set by any caller.
- `lib/core/services/llm/llm_chat_service.dart:1146–1149` —
  `_trackUsage` calls `config.onTokenUsage!(inputTokens, outputTokens,
  modelId)` only in the **non-streaming** `_callOpenRouter`/`_callOpenAI` path;
  the streaming paths (`_streamOpenRouter` 852–858, `_streamOllama`
  991–998, `_streamOpenAI` 1126–1133) call `_recordCompletion` but never
  `onTokenUsage`.
- `lib/core/services/llm/llm_chat_service.dart:845–851` — streaming path
  captures actual `prompt_tokens`/`completion_tokens` from the SSE `usage`
  block (or `prompt_eval_count`/`eval_count` for Ollama) and records them on
  the global `LlmUsageMeter`, but does not expose them to the caller
  (`ConversationManager`) for its per-session counter.

## Description

The `ConversationManager` tracks a `totalTokensUsed` counter (line 119) that
accumulates token estimates by adding `content.length ~/ 4` after each LLM
response (lines 223, 354, 412, 700). This `chars/4` heuristic counts every
four characters as one token, which is a rough approximation for English text
but typically under-counts for code/math and over-counts for tokens with
high byte-per-token ratios.

The `LlmChatService` already receives actual token counts from the provider
API. In the non-streaming path, `_trackUsage` reads the `usage` field from the
JSON response (llm_chat_service.dart:762–764). In the streaming paths, the
service parses the `usage` block from the final SSE chunk
(`include_usage: true` is set at lines 802, 1076) or reads Ollama's
`prompt_eval_count`/`eval_count` (lines 967–970). When the usage data is
present, actual counts replace the estimation in `_recordCompletion`; only
when it is absent does the service fall back to
`_estimateInputTokens` / `fullContent.length ~/ 4`.

However, these actual counts are recorded only on the global `LlmUsageMeter`
(via `recordUsage`). The `onTokenUsage` callback — which was the intended
hook for consumers to receive actual counts — is declared in
`LlmConfiguration` (line 31) but is never set by `ConversationManager`,
`TutorService`, or any other caller. A grep across `lib/` confirms zero
call sites assign `onTokenUsage`. The streaming paths do not call
`onTokenUsage` at all (they call `_recordCompletion` directly). And because
`LlmUsageRecord` has no `sessionId` (see companion issue
`budget-usage-record-lacks-session-id`), `ConversationManager` cannot look up
its session's actual tokens from the meter after the stream ends.

The result: the student sees an estimated token count in Session History and
on the Dashboard, while the actual API token counts are recorded elsewhere
(invisible per-session).

## Student impact

A student reviews their session history after a 45-minute lesson and sees
"15.2K tokens used." The actual count from the API might be 12.8K (the chars/4
heuristic over-counts by ~19%). If the student is trying to stay within their
live-token budget (Vision Next-Term §4.2), the inaccurate per-session number
makes it impossible to judge whether a single lesson is consuming a disproportionate
share of their allocation. The Dashboard's "tokens this session" metric is
similarly unreliable.

## Steps to reproduce (real student journey)

1. Student configures an API model that returns usage data (OpenRouter with
   `include_usage: true`).
2. Student starts a tutoring lesson and exchanges several turns with the
   tutor (text questions, image submission, answer review, post-lesson
   summary).
3. Student ends the lesson. `ConversationManager.totalTokensUsed` has
   accumulated `content.length ~/ 4` for each response (lines 223, 354, 412,
   700).
4. Student opens Session History → selects the completed lesson.
   `TutorSession.totalTokensUsed` (tutor_session_model.dart:55) shows the
   estimated value.
5. Student opens Settings → LLM Task Manager → filter by `tutor`. The per-task
   records show actual token counts (from the streaming path's
   `_recordCompletion`), but these do not match the session's
   `totalTokensUsed` because the session counter uses estimation.

## Expected per vision vs Actual

- **Expected:** `ConversationManager.totalTokensUsed` reflects actual API
  token counts for every turn where the provider returns usage data. When the
  `onTokenUsage` callback is wired (or when records are looked up by
  `sessionId` from the `LlmUsageMeter`), the per-session `totalTokensUsed`
  matches the sum of actual input + output tokens for that session's calls.
- **Actual:** `totalTokensUsed` is incremented by `content.length ~/ 4` after
  each LLM response (conversation_manager.dart:223, 354, 412, 700). The
  `onTokenUsage` callback (llm_chat_service.dart:31) is never wired. The
  streaming paths do not call `onTokenUsage`. `LlmUsageRecord` has no
  `sessionId`, so post-stream lookup is impossible.

## Code analysis

```
lib/features/teaching/services/conversation_manager.dart:119
  int totalTokensUsed = 0;              // per-session counter

conversation_manager.dart:223
  totalTokensUsed += response.length ~/ 4;   // lesson-plan generation (chat)

conversation_manager.dart:354
  totalTokensUsed += assistantContent.length ~/ 4;  // sendMessage stream

conversation_manager.dart:412
  totalTokensUsed += assistantContent.length ~/ 4;  // image analysis stream

conversation_manager.dart:700
  totalTokensUsed += summary.length ~/ 4;           // post-lesson summary

conversation_manager.dart:727
  totalTokensUsed: totalTokensUsed,  // → TutorSession.totalTokensUsed

lib/core/services/llm/llm_chat_service.dart:31
  final void Function(int inputTokens, int outputTokens, String model)?
      onTokenUsage;    // never set by any caller (grep confirms zero assignments)

lib/core/services/llm/llm_chat_service.dart:845-851
  if (lastUsage != null) {
    inputTokens = lastUsage['prompt_tokens'];   // actual from API
    outputTokens = lastUsage['completion_tokens'];
  } else {
    inputTokens = _estimateInputTokens(message, systemPrompt);  // fallback
    outputTokens = fullContent.length ~/ 4;                      // fallback
  }
  _recordCompletion(...);   // records actual tokens on LlmUsageMeter
  // but onTokenUsage is NOT called in streaming paths
```

## Solidification criteria

A student completes a lesson that exchanges 6 tutor turns (text + image
analysis + summary), each via `chatStream`. After the lesson, the
`TutorSession.totalTokensUsed` equals the sum of actual `prompt_tokens` +
`completion_tokens` returned by the LLM provider for those 6 calls (within
±1 token tolerance). The estimate is no longer used.

Concretely:
1. Wire the `onTokenUsage` callback (or a similar streaming usage callback)
   from `ConversationManager` into the `LlmConfiguration` used by its
   `LlmService`, OR add `sessionId` to `LlmUsageRecord` (companion issue
   `budget-usage-record-lacks-session-id`) and look up actual token counts
   per session after the stream completes.
2. Replace every `totalTokensUsed += content.length ~/ 4` with the actual
   API-returned input + output token counts.
3. Ensure the streaming paths (`_streamOpenRouter`, `_streamOllama`,
   `_streamOpenAI`) expose actual usage when available (they already do for
   `_recordCompletion`; the `onTokenUsage` hook needs the same data).
4. Add a unit test on `ConversationManager` recording `totalTokensUsed`
   that stubs the `LlmService` to return a known token count (e.g.
   `inputTokens: 100, outputTokens: 200`) and asserts
   `totalTokensUsed == 300` rather than `content.length ~/ 4`.
