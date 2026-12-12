# Mentor context does not inject semantic search results / source-topic link confidence

Status: claimed by vision-solidifier at 2026-10-26T02:19:08Z (took over from sk-vision-agent, stale)
## Vision ref

`docs/vision_next_term.md` §3.1: "List context the LLM *needed* (mastery weak topics?
adherence? lesson history? uploaded PDFs?) vs what `AgentLoop` system prompt actually
injects (gap → context-enrichment issue)."

`docs/vision_next_term.md` §2.1 acceptance: "Every agent tool (`CreatePlanTool`,
`ScheduleLessonTool`, …) has an e2e trace proving it is reachable from a realistic
student utterance."

## Closeness assessment

DRIFTING — `search_sources`, `read_source_content`, and `revisit_sources` tools are now
registered in `llmAgentToolsProvider` and traced through `AgentLoop`
(`tool_trace_coverage_test.dart`). The mentor context builder
(`mentor_context_builder.dart:405-463`) injects per-syllabus source **titles** via
`_appendSourceInventory()`, but it does NOT inject **semantic search results** — the
actual chunk content that is relevant to the student's current question. So while the
mentor knows the student has uploaded "Organic Chemistry (textbook)", it cannot proactively
cite "Chapter 4 covers aldol condensation on pages 102–105" unless explicitly asked to
call `search_sources`.

## Severity

Medium — the mentor can name the source but cannot proactively ground its answer in
specific textbook content, reducing trustworthiness per `agent_must_read.md` §correctness.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart:405-463` — injects source
  titles only, not chunk content or semantic search results.
- `lib/features/mentor/services/tools/search_sources_tool.dart` — tool exists but is
  only callable through `AgentLoop` in mentor mode, not proactively injected.
- `dry-run-test/scenario_ingestion_pdf_to_knowledge_base.md:42` — "Semantic search
  results across chunks | NO".
- `dry-run-test/scenario_teacher_feedback_loop.md:45` — "Available explanation
  modalities | NO".

## Description

A student asks "What did my textbook say about aldol condensation?" The mentor can
call `search_sources` to find the relevant chunk, but the semantic search results are
not pre-injected into the context prompt. If the student asks a follow-up question
("And what about the mechanism?"), the mentor must call `search_sources` again rather
than having the prior results available.

## Steps to reproduce

1. Student has uploaded "Organic Chemistry" textbook with chunks about aldol
   condensation (pages 102–105).
2. Student asks: "What did my textbook say about aldol condensation?"
3. Mentor calls `search_sources` → returns chunk from page 102.
4. Student asks: "And the reaction mechanism?" — mentor has no memory of the prior
   search result and must re-inject via tool call.

## Expected per vision vs Actual

- **Expected:** Mentor context includes relevant semantic search results (chunk text
  + page numbers + headings) so the mentor can cite specific textbook content
  proactively and maintain continuity across follow-up questions.
- **Actual:** Only source titles are injected; chunk content is not available without
  an explicit tool call.

## Solidification criteria

Inject relevant search results (top-3 chunks by semantic similarity to the current
user message) into the mentor context prompt via a retrieval-augmented-generation
(RAG) step in `MentorContextBuilder`. Add a test verifying the context string contains
chunk text or page numbers from the source. Update
`dry-run-test/scenario_ingestion_pdf_to_knowledge_base.md` context-audit table.
