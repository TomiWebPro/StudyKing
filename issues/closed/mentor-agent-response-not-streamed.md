# Mentor agent responses are not streamed — UI freezes during agentic planning/scheduling turns
Status: claimed by sk-vision-solidifier at 2026-10-16T09:01:45Z
## Vision ref

`agent_must_read.md` §25–30 (conversational interaction) and §49–67 (Mentor Mode
as a persistent, conversational companion):

> "This mode exists to support the student outside of lessons and should
> function more like an intelligent academic mentor, planner, and assistant."
> ...
> "The system should proactively engage students with reminders, prompts,
> revision nudges, lesson notifications, accountability messaging, and practice
> encouragement." (`agent_must_read.md` §98)

The mentor must feel like a live, responsive conversation partner. A student
asking the mentor to plan or schedule expects to see the reply appear as it is
generated, exactly as the teaching tutor streams (`LlmService.chatStream`).

`docs/vision_next_term.md` §2.1 also expects the agent path to be agentic
(think→act→observe, tool calls) — but agentic operation must not silently
discard the streaming contract the UI already implements.

## Closeness: DRIFTING

The mentor chat UI (`MentorScreen`) is explicitly built for streaming: it
inserts a `isStreaming: true` placeholder bubble and appends each chunk
progressively (`mentor_screen.dart:304`, `:309`, `:334-345`). However, when an
API key is configured — i.e. the *only* functional mentor mode — the agent path
is taken and the entire `Stream<String>` yields a single chunk *after* two
blocking operations complete:

1. `await _agent.chat(...)` runs the full `AgentLoop` to completion via the
   non-streaming `_llmService.chat` (`agent_loop.dart:75`), executing every
   tool call (plan creation, scheduling, etc.) before returning anything.
2. `await _storeMentorSessionSummary(content)` runs a second blocking LLM
   summarization call to long-term memory *before* the first byte is yielded.

So instead of a live, word-by-word reply the student sees a frozen "typing…"
bubble for the whole duration of the agent turn (often 10–30 s when a tool
internally calls the LLM), then the entire response appears at once. We are
getting closer on agentic *tooling* (tools are registered and functional), but
**deviating** on the responsive conversational UX the mentor's own UI promises.

## Severity

Medium — the mentor still produces correct content and respects confirmation
discipline (no silent schedule changes), but the live conversation feels dead
during every agentic turn (planning, scheduling, rescheduling), which is exactly
when a student most needs to see that the mentor is alive and working. On a slow
or metered connection a stalled "typing…" bubble can look like a hang,
causing the student to abandon the request.

## Affected area

- `lib/features/mentor/services/mentor_service.dart:194-204` — agent branch of
  `chat()` blocks on `await _agent.chat(...)`, then on
  `await _storeMentorSessionSummary(content)`, then `yield content` (one chunk).
- `lib/core/services/llm_agent/agent_loop.dart:75` — uses the non-streaming
  `_llmService.chat(...)` for every agent turn instead of `chatStream`.
- `lib/features/mentor/presentation/mentor_screen.dart:304,309,334-345` — UI
  inserts a streaming placeholder and appends chunks, but receives only one.

## Description

`MentorService.chat()` declares `Stream<String>` and has a genuine streaming
fallback (the `else` branch at `mentor_service.dart:215-245` uses
`_llmService.chatStream` and yields chunks progressively). But the streaming
fallback is only reached when `_agent == null`, which happens solely when no API
key is configured — in which case `chatStream` immediately yields
"API key not configured…" (`llm_chat_service.dart:406`) and is non-functional.

Therefore the *functional* mentor (API key set → `_agent != null` → line 182
branch) never streams. The `AgentLoop` buffers the whole turn via
`_llmService.chat` (line 75) and `MentorService` buffers a second LLM call
(`_storeMentorSessionSummary`) before yielding. The two together collapse the
stream contract to a single late chunk.

## Student impact

A student opens the mentor and types, "Book me a lesson on quadratic equations
for 3pm tomorrow and draft a 30-day plan for my Algebra course." The mentor
acknowledges (one buffered chunk appears after ~15–30 s of frozen "typing…"),
during which the student has no signal that the agent is calling
`ScheduleLessonTool`/`CreatePlanTool` (which themselves make LLM calls). The
student may think the app froze and navigate away, abandoning a planning
journey that vision §49–67 says the mentor should own ("creating or modifying
study roadmaps", "scheduling lessons", "adjusting study pacing").

## Steps to reproduce (real student journey)

1. Configure an API key in Settings → AI Provider (without a key the mentor is
   non-functional, see `mentor_service.dart:314`/`:321`).
2. Open the Mentor tab and send: "Plan a 30-day study roadmap for Algebra and
   schedule a lesson on linear equations."
3. `MentorService.chat()` takes the `if (_agent != null)` branch
   (`mentor_service.dart:182`).
4. The screen shows a frozen `isStreaming: true` bubble
   (`mentor_screen.dart:304,309`) while `_agent.chat` runs the
   `AgentLoop` (tool calls to `CreatePlanTool`/`ScheduleLessonTool`, each
   blocking on LLM calls via `agent_loop.dart:75`) and then
   `_storeMentorSessionSummary` (`mentor_service.dart:203`) runs a second LLM
   call.
5. Only after both complete does the screen receive its single chunk
   (`mentor_service.dart:204`) and render the full reply.

## Expected per vision vs Actual

- **Expected:** The mentor replies progressively while tools are invoked — the
  student sees the response stream in word-by-word, with an in-progress affordance
  when a tool is running. Streaming is preserved end-to-end (the UI already
  supports it).
- **Actual:** With an API key, the agent path blocks the entire turn (incl. a
  post-hoc summary call) and yields one chunk (`mentor_service.dart:204`);
  `AgentLoop` uses the non-streaming `chat` (`agent_loop.dart:75`), so no tokens
  are streamed to the UI during agentic tool use.

## Code analysis

- `lib/features/mentor/services/mentor_service.dart:182` — `if (_agent != null)`
  selects the agent branch for any configured user.
- `lib/features/mentor/services/mentor_service.dart:194` —
  `final response = await _agent.chat(...)` blocks until the full `AgentLoop`
  (with tool calls) is done.
- `lib/features/mentor/services/mentor_service.dart:203` —
  `await _storeMentorSessionSummary(content)` runs a second blocking LLM call
  *before* yielding, doubling the silent stall.
- `lib/features/mentor/services/mentor_service.dart:204` — `yield content`
  emits a single chunk; no incremental streaming.
- `lib/core/services/llm_agent/agent_loop.dart:75` —
  `final result = await _llmService.chat(...)` (non-streaming) for every agent
  turn; `LlmService.chatStream` exists (`llm_chat_service.dart:396`) but is not
  used by the loop.
- `lib/core/services/llm_agent/llm_agent.dart:34-47` — `LlmAgent.chat` returns
  `Future<AgentResponse>` (no stream), locking the loop into buffered turns.
- `lib/features/mentor/presentation/mentor_screen.dart:304,309,332-348` — UI
  contracts expect streaming (placeholder bubble + chunk append), so the single
  chunk is a latent contract violation, not a missing UI feature.

## Solidification criteria

A student with an API key sends a planning/scheduling request and watches the
mentor's reply stream progressively while any tool call is in flight (with a
distinct "working…" affordance during tool execution). Concretely:
`AgentLoop.run` streams text tokens (via `LlmService.chatStream`) and only
buffers the structured `TOOL_CALL:` markers until a complete tool call is
detected; `MentorService.chat` forwards those tokens as they arrive
(`yield chunk`) and performs `addAssistantMessage`/`storeMentorSessionSummary`
*after* streaming completes. A widget test asserts that for a multi-token agent
reply the mentor screen receives more than one stream chunk (i.e. progressive
rendering), not a single final chunk.
