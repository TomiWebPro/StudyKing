# PrepTool subclasses execute synchronously during live conversation instead of deferring to IdleExecutor

Status: claimed by vision-solidifier at 2026-10-20T08:52:30Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent
> background queue): PDF/textbook parsing → knowledge base; Question-bank
> expansion (variants …); Lesson pre-generation (blocks, examples, exercises,
> homework, recap) ahead of each scheduled lesson; Mastery/plan refresh."

`docs/vision_next_term.md` §4.2:
> "Live tasks stay lean: conversational delivery, adaptive explanation, answer
> review, encouragement — reading pre-built artefacts, not synthesising the course
> from zero."

`docs/vision_next_term.md` §0 (Token principle):
> "preparation of courses must take the **majority of tokens**, not live chat."

## Closeness

DRIFTING. The four `PrepTool` subclasses (`IngestPdfToKbTool`,
`EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`, `RefreshMasteryTool`)
have been created, registered in the agent tool registry
(`llm_agent_providers.dart:266-292`), and equipped with budget checks, per-subject
opt-in gates, correct `feature`/`taskType` attribution, and estimated token counts —
all of which closes the previously-filed `prep-tools-missing.md` and
`prep-enqueue-prep-tool-not-wired.md` gaps. However, because they are registered as
ordinary `AgentTool` instances in the shared `ToolRegistry`, the `AgentLoop`
executes them **synchronously** (`agent_loop.dart:129` and `agent_loop.dart:325`)
whenever the LLM emits a tool-call marker during a **live** mentor or teaching
conversation. `IngestPdfToKbTool.execute()` makes a real `_llmService.chat()`
call (`ingest_pdf_to_kb_tool.dart:182-187`) and
`EnqueueQuestionVariantsTool.execute()` calls `_variantService.generateVariants()`
directly (`enqueue_question_variants_tool.dart:138`) — neither delegates to
`IdleExecutor.enqueuePrepTool`. This means prep work intended for off-period
execution instead stalls the live conversation and burns tokens during the
live turn, contradicting Vision §4.1 ("all off-period via `IdleExecutor`") and
§4.2 ("Live tasks stay lean"). We are closer than before (the tools exist and are
correctly attributed), but the execution model still contradicts the core prep-heavy
token thesis.

## Severity

Major — directly breaks the prep-heavy token principle for any student who
asks the mentor to prepare content during a live chat. The mentor
conversation stalls on LLM calls that Vision §4.1 requires to happen
off-period. Even though the tokens are correctly attributed to a prep
`taskType`, they are spent *during* the live turn, diluting the
"preparation dominates tokens" thesis when a student uses the conversational
path for prep requests rather than the bulk-upload or post-lesson paths.

## Affected area

- `lib/core/services/llm_agent/agent_loop.dart:129` (`.run()`) and
  `:325` (`.runStream()`) — `tool.execute(toolArgs)` executes any registered
  tool synchronously, including `PrepTool` subclasses.
- `lib/core/providers/llm_agent_providers.dart:266-292` — the four `PrepTool`
  subclasses are registered in `llmAgentToolsProvider`, making them invocable
  by the agent during live conversation.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:182-187` —
  `execute()` makes a live `_llmService.chat(feature: 'pdf_ingestion')` call.
- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart:138` —
  `execute()` calls `_generateVariants()` directly, not through `IdleExecutor`
  (despite the tool name suggesting deferred enqueueing).
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:126-138` —
  `execute()` calls `_lessonAgentService.generateLesson()` directly.
- `lib/features/mentor/services/tools/refresh_mastery_tool.dart:103-105` —
  `execute()` calls `_masteryService.getWeakTopics()` / `getAtRiskQuestions()`
  synchronously; also records estimated (not actual) tokens on the meter.
- `lib/features/teaching/services/conversation_manager.dart:442` — teaching mode
  routes turns through the same `AgentLoop.runStream` with the same shared
  `ToolRegistry`, so the prep tools are equally invocable during live lessons.
- `lib/features/mentor/services/mentor_service.dart:218` — mentor mode routes
  through `_agent.chatStream()` which uses the same `AgentLoop`.

## Description

The agent loop's tool execution model has no awareness of `PrepTool` vs.
regular `AgentTool`. When the LLM emits `TOOL_CALL: ingest_pdf_to_kb` (or any
of the other three prep tools) during a live conversation, the loop calls
`tool.execute(toolArgs)` and blocks the conversation on the result. The tools
themselves enforce budget and subject-opt-in gates, and they stamp the correct
`feature`/`taskType` on the `LlmTask` and `LlmUsageRecord` — so the token
*attribution* is correct. But the work executes **during the live turn**, not
deferred to off-period via `IdleExecutor`.

Two sub-problems compound this:

1. `EnqueueQuestionVariantsTool` is misleadingly named. Its tool name is
   `enqueue_question_variants`, implying deferred execution, but `execute()`
   calls `_variantService.generateVariants()` directly — it never calls
   `IdleExecutor.enqueuePrepTool`.

2. Teaching mode (`ConversationManager`) shares the same `AgentLoop` and
   `ToolRegistry` as the mentor (injected via `TutorService.startLesson` at
   `tutor_service.dart:206`), so a live lesson can also trigger synchronous
   prep LLM calls.

The post-lesson prep path in `TutorService` (`_enqueueNextTopicPrep` at
`tutor_service.dart:647`) *does* correctly use `enqueuePrepTask` →
`IdleExecutor.enqueuePrepTool`, proving the off-period wiring exists — but
the mentor/teaching conversational path has no equivalent deferral.

## Student impact

A student says "I want to learn Organic Chemistry in 180 days" and uploads a
textbook PDF. The mentor responds by calling `ingest_pdf_to_kb`, which makes a
live LLM call to parse the entire text into chunks *during the conversation*.
The student must wait for the parsing to complete before getting a reply,
tokens are burned during the live turn, and the conversation stalls. This
directly violates Vision §4.1 ("all off-period via `IdleExecutor`") and §4.2
("Live tasks stay lean"). The correct behaviour: the mentor should acknowledge
the request and queue the PDF ingestion for off-period processing via
`IdleExecutor`, responding "I'll parse your textbook overnight and have
knowledge-base chunks ready for your lessons."

## Steps to reproduce (real student journey)

1. Student opens the mentor chat and says: "I just uploaded my chemistry
   textbook. Can you prepare knowledge-base chunks from it?"
2. The LLM emits a tool call for `ingest_pdf_to_kb`.
3. `AgentLoop.runStream` (`agent_loop.dart:325`) executes
   `IngestPdfToKbTool.execute()` synchronously.
4. Inside `execute()`, `_llmService.chat(feature: 'pdf_ingestion')` fires a live
   LLM call (`ingest_pdf_to_kb_tool.dart:182-187`), blocking the conversation
   while the full text is parsed into chunks.
5. The student's live conversation is stalled by off-period prep work that Vision
   §4.1 requires to be deferred.

## Expected per vision vs Actual

- **Expected:** When the LLM invokes a `PrepTool` during a live conversation,
  the `AgentLoop` should recognise it as a prep tool and enqueue it via
  `IdleExecutor.enqueuePrepTool` for off-period execution, returning a
  confirmation to the student ("I'll prepare this while you're away"). The
  actual LLM call should happen during idle/away time, not during the live
  turn. `TutorService._enqueueNextTopicPrep` already demonstrates the correct
  pattern (`tutor_service.dart:647-662`).
- **Actual:** `AgentLoop.runStream` (`agent_loop.dart:325`) calls
  `tool.execute(toolArgs)` synchronously for every tool, including prep tools.
  `IngestPdfToKbTool.execute()` makes a live LLM call
  (`ingest_pdf_to_kb_tool.dart:182-187`), `EnqueueQuestionVariantsTool.execute()`
  generates variants directly (`enqueue_question_variants_tool.dart:138`), and
  `PreGenerateLessonTool.execute()` calls `generateLesson()` directly
  (`pre_generate_lesson_tool.dart:126-138`). None defer to `IdleExecutor`.

## Code analysis (file:line)

- `agent_loop.dart:129` — `toolResult = await tool.execute(toolArgs);` in
  `run()`: no check for `PrepTool`; executes synchronously.
- `agent_loop.dart:325` — same pattern in `runStream()`: executes synchronously.
- `llm_agent_providers.dart:266-292` — the four `PrepTool` subclasses
  (`IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`,
  `RefreshMasteryTool`) are registered in the `llmAgentToolsProvider` list.
- `ingest_pdf_to_kb_tool.dart:182-187` — `execute()` calls
  `_llmService.chat(message: prompt, …, feature: 'pdf_ingestion')` — a live
  LLM call during conversation.
- `enqueue_question_variants_tool.dart:138` — `execute()` calls
  `_generateVariants(question, count)` → `_variantService.generateVariants()`
  directly; no `IdleExecutor` integration despite the tool name
  `enqueue_question_variants`.
- `pre_generate_lesson_tool.dart:126-138` — `execute()` calls
  `_lessonAgentService.generateLesson(…)` directly.
- `refresh_mastery_tool.dart:103-105` — `execute()` calls
  `_masteryService.getWeakTopics()` and `getAtRiskQuestions()` synchronously;
  also records estimated tokens (`inputTokens: 500, outputTokens: 500`) on the
  meter even though no LLM call is made.
- `conversation_manager.dart:442` — teaching mode routes through
  `agentLoop.runStream(…)` with the same shared `ToolRegistry` (injected at
  `tutor_service.dart:206`).
- `mentor_service.dart:218` — mentor mode routes through `_agent.chatStream(…)`.
- `tutor_service.dart:521-558` — post-lesson prep tasks *do* correctly use
  `enqueuePrepTask` → `IdleExecutor.enqueuePrepTool`, proving the off-period
  pattern exists but is not applied to conversational tool calls.

## Solidification criteria

1. `AgentLoop.runStream` (and `run`) detect when the resolved tool is a
   `PrepTool` (via `is` check or a registry flag) and, instead of calling
   `tool.execute()` synchronously, enqueues the work via
   `IdleExecutor.enqueuePrepTool` with the tool's `feature`, `taskType`,
   `subjectId`, and estimated token counts, then yields a confirmation message
   to the student ("I'll prepare this while you're away").
2. `EnqueueQuestionVariantsTool` is either renamed (e.g. `generate_question_variants`)
   to match its actual behaviour, or refactored so its `execute()` delegates to
   `IdleExecutor.enqueuePrepTool` and returns a queued result.
3. `RefreshMasteryTool` (which makes no LLM call — only reads data) either
   remains a lightweight tool but does not record estimated tokens on the meter,
   or is also deferred to `IdleExecutor` for consistency.
4. Teaching mode (`ConversationManager`) uses the same deferral logic so live
   lessons never stall on prep LLM calls (Vision §4.2: "Live tasks stay lean").
5. A unit test constructs an `AgentLoop` with a `PrepTool` that records an LLM
   call, invokes `runStream` with a `TOOL_CALL:` for that tool, and asserts that
   the tool's LLM work did **not** execute during the stream (the LLM call was
   not made) and that the `IdleExecutor` queue contains the deferred task.
