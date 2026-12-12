# LLM has no source-content reader tool — plans lessons/questions from metadata, never the material
Status: claimed by sk-vision-solidifier at 2026-10-20T01:33:35Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §5-9 (structured knowledge system the AI actually uses) + `docs/vision_next_term.md` §3.1 (context the LLM needed vs what the prompt/tools provide) + §4.1 (PDF→KB chunk→embed→link to topics/syllabi).

## Closeness: DRIFTING

Tools exposing derived data exist (syllabus tree, question search, lesson history with optional blocks, stats/weak/adherence); no tool reads the source material itself (page/chapter/chunk/transcript/figure). The LLM plans lessons and banks from metadata while the organized content it needs sits behind an unreadable JSON string.

## Severity

Major — lesson/question planning starved of source context.

## Affected area

- `lib/core/providers/llm_agent_providers.dart`
- `lib/features/mentor/services/tools/`

## Description

- 16 registered tools (`llm_agent_providers.dart:64-135`): schedule/rest-day, search_questions, stats, generate_blocks, create/modify_plan, weak_topics, adherence, lesson_history, practice_session, syllabus_structure, ingest_pdf, variants, pre_generate, refresh_mastery. Zero `web_search/fetch_url/seed_curriculum/get_source_content/read_chunk/get_transcript` (grep in `lib/` → no matches).
- `GetSyllabusStructureTool` is a DB explorer (subjects/topics/dependency order), not a content reader. `SearchQuestionsTool` searches derived questions. `GetLessonHistoryTool.includeContent` (`get_lesson_history_tool.dart:51,67,135-139`) returns *lesson blocks*, not source pages/chunks/transcripts.
- `IngestPdfToKbTool` takes text in (`:53` "Text content extracted…"), chunk→embed→link pipeline from §4.1 doesn't exist (see also closed `embeddings-dead-code-no-semantic-retrieval.md`).

## Student impact

"Plan lessons from my Chapter 4" or "make a bank from the lecture's middle third" fails: the agent can list topics and old lessons but cannot open the chapter, read its chunks, or cite pages. Plans and banks are metadata-driven guesses.

## Steps to reproduce

1. Ingest an organized multi-chapter source.
2. Ask mentor "plan 3 lessons from Chapter 4 using my PDF, citing pages."
3. No tool can list chapters, read chapter chunks, or return page refs — agent answers from topic titles + prior lessons.

## Expected per vision vs Actual

- **Expected:** `list_source_chapters/pages`, `read_source_chunk/page_range`, `read_transcript_segment`, page-cited planning; (per §4.1) chunk→embed→link KB backing semantic read.
- **Actual:** metadata-only tools; source `chunks` JSON unreadable to the agent.

## Code analysis (file:line)

- `lib/core/providers/llm_agent_providers.dart:20,35-135` (note `SwitchProviderTool` import with no registration — same file, same class of wiring gap).
- `lib/features/mentor/services/tools/get_syllabus_structure_tool.dart:30-97`.
- `lib/features/mentor/services/tools/search_questions_tool.dart`.
- `lib/features/mentor/services/tools/get_lesson_history_tool.dart:51-67,107-139`.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:53`.

## Solidification criteria

Agent lists chapters/pages of a source, reads a page range/chunk set with page refs, and produces a lesson/bank citing them; e2e trace proves plan→schedule→teach→practice grounded in source pages, with token spend attributed to prep categories.
