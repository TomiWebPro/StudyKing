# No `search_sources` / `revisit_sources` agent tools — mentor cannot search or surface ingested material conversationally

Status: claimed by vision-solidifier at 2026-10-17T15:48:04Z
## Vision ref

`agent_must_read.md` §5-9 (structured knowledge system the AI actually uses):
> "The question system is central to the product vision: questions should be organized,
> categorized, linked to sources/topics/syllabi."

`agent_must_read.md` §10:
> "Students should be able to upload large amounts of study materials... The system should
> intelligently process, organize, classify, validate, and integrate this material into the
> broader learning system."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

Dry-run-test `scenario_ingestion_pdf_to_knowledge_base.md` Step 3 (PARTIAL):
> "Mentor can cite the textbook when answering questions."

## Closeness: MISSING

The mentor `AgentLoop` has `ReadSourceContentTool` registered (`llm_agent_providers.dart:210-213`)
which can read a specific source's page/cited chunks. But there is **no `search_sources` tool**
for semantic/keyword search across ingested content, and **no `revisit_sources` tool** for a
paged revisit view of all materials. The mentor cannot fulfill "Find the section on aldol
condensation in my textbook" — it can only read a source the LLM already knows the ID of. The
`embeddings-dead-code-no-semantic-retrieval.md` (closed) track was about raw embedding
infrastructure; the agent-tool gap for conversational search/revisit remains.

## Severity

Major — a student who uploads a 500-page textbook cannot ask the mentor to "search for X" or
"show me recently read sources." Plans and question banks are metadata-driven instead of grounded
in content the mentor can retrieve on demand.

## Affected area

- `lib/core/providers/llm_agent_providers.dart` — `llmAgentToolsProvider` (21 tools; no `search_sources`/`revisit_sources`)
- `lib/features/mentor/services/tools/` — no `search_sources_tool.dart` or `revisit_sources_tool.dart`
- `lib/features/ingestion/data/repositories/source_repository.dart` — has `getByStudent` (count only); no full-text or semantic search API

## Description

- `llmAgentToolsProvider` registers 21 tools (`llm_agent_providers.dart:75-223`): schedule, rest-day,
  wellbeing, search_questions, stats, generate_blocks, create/modify_plan, weak_topics, adherence,
  lesson_history, practice_session, syllabus_structure, switch_provider, switch_syllabus_focus,
  review_mistakes, ingest_pdf_to_kb, enqueue_question_variants, pre_generate_lesson,
  refresh_mastery, read_source_content. **None is a content-search or source-revisit tool.**
- `ReadSourceContentTool` (`read_source_content_tool.dart:26-80`) reads a specific source by ID
  and page range — it requires the LLM to already know the source ID and page. There is no
  tool that accepts a query string and returns matching chunks/pages across all sources.
- `SearchQuestionsTool` (`search_questions_tool.dart`) scans the **derived question bank**
  (substring match over `getAll()`), not source content. A student asking "what did my
  textbook say about aldol condensation" gets question-bank hits, not textbook pages.
- The revisit view (Step 5 of the ingestion scenario) has no agent tool — `revisit_sources` is
  absent, so the mentor cannot offer "let's look at the sources you uploaded last week."

## Student impact

A student uploads an Organic Chemistry textbook and later asks the mentor, "Where in my
textbook does it discuss aldol condensation?" The mentor has `read_source_content` but no
`search_sources` tool — it cannot search across the textbook's pages. It can only fall back to
listing source titles (metadata) and guessing. The "plan lessons from my Chapter 4 using my
PDF, citing pages" journey fails: the agent can list sources but cannot search or cite specific
content.

## Steps to reproduce

1. Student uploads a multi-chapter PDF textbook.
2. In mentor chat, ask: "Find the section on aldol condensation in my textbook."
3. Observe: the mentor has `read_source_content` (requires known source ID + page range) but
   no `search_sources` tool. It cannot perform a semantic/keyword search across ingested chunks.
   It falls back to `search_questions` (question bank, not source content) or yields a generic
   "I don't have that content" response.
4. Ask: "Show me the sources I uploaded last week."
5. Observe: no `revisit_sources` tool exists — the mentor cannot surface recent or previously
   read materials conversationally.

## Expected per vision vs Actual

- **Expected:** A `SearchSourcesTool` that accepts a query string and returns matching chunks
  with source ID + page citation, and a `RevisitSourcesTool` that lists recently uploaded or
  accessed sources with a paged/offset interface. Both reachable through `AgentLoop`.
- **Actual:** `registeredToolNames` in `fakes.dart:128-151` includes `read_source_content`
  (20 entries) but no `search_sources` or `revisit_sources`. `scenario_validation_test.dart`
  would assert `search_sources -> MISSING` and `revisit_sources -> MISSING`.

## Code analysis (file:line)

- `lib/core/providers/llm_agent_providers.dart:75-223` — `llmAgentToolsProvider` returns a
  list of 21 `AgentTool` instances; no search/revisit entry exists.
- `test/integration/agentic_e2e/fakes.dart:128-151` — `registeredToolNames` set has 20 entries
  (production has 21 after `read_source_content`); no `search_sources` or `revisit_sources`.
- `lib/features/mentor/services/tools/search_questions_tool.dart:1-60` — scans question bank
  (`questionRepository.getAll()` + substring `.contains()`), not source chunks.
- `lib/features/mentor/services/tools/read_source_content_tool.dart:26-80` — reads a single
  source by ID + page range; no query-based retrieval.
- `lib/features/ingestion/data/repositories/source_repository.dart` — `getByStudent` returns
  `List<Source>` metadata only; no `search()` or `semanticSearch()` method exists.

## Solidification criteria

A `SearchSourcesTool` exists and is registered in `llmAgentToolsProvider`, accepts a `query`
string parameter, and returns matching chunks with `sourceId` + `pageNumber` citations. A
`RevisitSourcesTool` lists recently uploaded/accessed sources with paginated output. Both
appear in `registeredToolNames`. An e2e trace proves the mentor can search ingested content
after a student asks "where does my textbook discuss X." Unit tests at
`test/features/mentor/services/tools/search_sources_tool_test.dart` and
`test/features/mentor/services/tools/revisit_sources_tool_test.dart` verify query routing and
pagination.
