# No prep-heavy LLM agent tools — off-period work cannot be delegated to the agent

Status: claimed by prep-tool-builder at 2026-10-16T10:41:58Z (took over from sk-prep-builder, stale)
## Vision ref

`docs/vision_next_term.md` §4.3 (LLM prep toolbox):
> "LLM prep toolbox (agent tools, all `Result<T>`, all unit-tested):
> `IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`,
> `RefreshMasteryTool`. Each tool declares est. tokens + needs-network/CPU class."

`docs/vision_next_term.md` §4.1:
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background
> queue): PDF/textbook parsing → knowledge base; Question-bank expansion; Lesson
> pre-generation; Mastery/plan refresh."

## Closeness: MISSING

All 11 registered mentor tools (`llmAgentToolsProvider`,
`lib/core/providers/llm_agent_providers.dart:27-83`) are **interactive** domain tools
(`create_plan`, `schedule_lesson`, `search_questions`, etc.) — none are **off-period prep
tools**. The four prep tools named in vision §4.3 — `IngestPdfToKbTool`,
`EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`, `RefreshMasteryTool` — **do not
exist** anywhere in `lib/features/mentor/services/tools/` or elsewhere. The
`IdleExecutor` exists but has no prep-tool integration — it only enqueues generic
callbacks, not structured `AgentTool`-based prep tasks with token estimates.

## Severity

Major — the "preparation dominates tokens" thesis cannot be realised without agent tools
that the mentor can delegate to off-period work.

## Affected area

`lib/features/mentor/services/tools/` — contains 11 domain tools; none are prep tools.
No `ingest_pdf_to_kb_tool.dart`, `enqueue_question_variants_tool.dart`,
`pre_generate_lesson_tool.dart`, or `refresh_mastery_tool.dart` exists.

## Student impact

A student says "I want to learn IB Chemistry in 90 days." The mentor cannot delegate
off-period prep tasks (parse the textbook PDF, generate question variants, pre-build
lesson blocks, refresh mastery) to the agent's background queue. Live lessons start with
no pre-built material.

## Steps to reproduce

1. Student uploads a textbook PDF and says "Learn me IB Chemistry."
2. Observe: no agent tool exists to parse the PDF into a knowledge base, generate
   question variants, or pre-generate lesson blocks ahead of scheduled lessons.
3. The mentor can only respond conversationally — it cannot enqueue structured prep work.

## Expected per vision vs Actual

- **Expected:** Four prep tools (`IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`,
  `PreGenerateLessonTool`, `RefreshMasteryTool`) registered in `llmAgentToolsProvider`,
  each returning `Result<T>`, each declaring est. tokens + CPU/network class. The
  `IdleExecutor` can enqueue them as structured tasks visible in `LlmTaskManagerScreen`.
- **Actual:** `lib/features/mentor/services/tools/` contains only interactive domain
  tools (`create_plan_tool.dart` through `get_syllabus_structure_tool.dart`). The
  `QuestionVariantService` exists (`docs/question_variant_pipeline.md`) but has no agent
  tool wrapper. No prep tools exist.

## Code analysis

- `lib/core/providers/llm_agent_providers.dart:45-83` — 11 tools registered; none are
  `IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`, or
  `RefreshMasteryTool`.
- `lib/features/mentor/services/tools/` — directory listing: `create_plan_tool.dart`,
  `create_practice_session_tool.dart`, `generate_lesson_blocks_tool.dart`,
  `get_adherence_trends_tool.dart`, `get_lesson_history_tool.dart`,
  `get_student_stats_tool.dart`, `get_syllabus_structure_tool.dart`,
  `get_weak_topics_tool.dart`, `modify_plan_tool.dart`, `schedule_lesson_tool.dart`,
  `search_questions_tool.dart` — no prep tools.
- `lib/features/mentor/services/tools/generate_lesson_blocks_tool.dart:6` — exists but
  is an interactive tool (calls LLM during teaching), not an off-period prep tool.

## Solidification criteria

A student says "Upload my Chemistry textbook and prepare everything." The mentor calls
`ingest_pdf_to_kb`, `enqueue_question_variants`, `pre_generate_lesson`, and
`refresh_mastery` as structured `AgentTool` tasks via `IdleExecutor`. Each task shows in
`LlmTaskManagerScreen` with token estimates and CPU/network class. Off-period prep tokens
exceed live tokens (testable assertion).
