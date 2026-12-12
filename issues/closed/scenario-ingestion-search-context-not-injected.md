# Mentor context does not inject semantic search results — LLM sees source titles but cannot cite textbook content

Status: claimed by sk-vision-solidifier at 2026-10-17T20:48:22Z
## Vision ref

`agent_must_read.md` §10 (structured knowledge system the AI actually uses):
> "The system should intelligently process, organize, classify, validate, and integrate this
> material into the broader learning system."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects (gap →
> context-enrichment issue)."

`docs/vision_next_term.md` §4.1 (Prep thesis):
> "PDF/textbook parsing → knowledge base (chunk → embed → link to topics/syllabi)."

Dry-run-test `scenario_ingestion_pdf_to_knowledge_base.md` Step 3 (PARTIAL):
> "When the student asks 'What did my textbook say about aldol condensation?', the mentor should
> find and quote the relevant chunk."

## Closeness: MISSING

The `MentorContextBuilder.buildContextPrompt()` now injects an **inventory** of uploaded
sources — per-syllabus titles, counts, and overflow (`mentor_context_builder.dart:108-131`,
`_appendSourceInventory`, lines 491-549). The mentor LLM can see *that* sources exist and *how
many*, but it cannot see *what they say*. There is no semantic-search or content-retrieval step
in the context builder that fetches chunks matching the student's current topic/question and
injects them as context. The `embeddings-dead-code-no-semantic-retrieval.md` (closed) tracked
the lack of embedding/vector-store infrastructure; this issue tracks the *context-injection*
side — even if a search tool existed, the context builder never pre-fetches or injects search
results into the system prompt.

## Severity

Major — lesson/question planning is metadata-driven. The mentor knows a textbook exists but
cannot cite its pages, so plans and explanations are guesses rather than grounded in the
student's actual material.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart` — `buildContextPrompt()`
  (lines 86-306): injects source inventory (titles/counts) but no chunk-level search results.
- `lib/core/data/repositories/source_chunk_repository.dart` or similar — no semantic search API
  consumed by the context builder.
- `lib/features/ingestion/services/chunked_content_processor.dart` — produces chunks but they
  are not retrievable by semantic query in the context builder.

## Description

- `MentorContextBuilder._getSourceInventory()` (line 491) calls
  `_sourceRepository.getByStudent()` and `_appendSourceInventory()` (line 510) appends **titles
  and counts** to the prompt — it never queries chunk content.
- No `_loadSourceContentForTopic()` or `_injectSearchContext()` method exists. The context
  builder has no retrieval step that takes the current syllabus goals / weak topics and
  fetches relevant chunks from the knowledge base.
- The `embeddings-dead-code-no-semantic-retrieval.md` (closed) issue tracked the *infrastructure*
  gap (no vector store, no embed callers). Even with that infrastructure in place, the context
  builder would still need to be wired to call it and inject results. That wiring is absent.
- `ReadSourceContentTool` (`read_source_content_tool.dart:40`) is a reactive *tool* — it fires
  only when the LLM explicitly calls it mid-conversation. The system prompt never proactively
  injects "here are the chunks relevant to your question" so the LLM can answer groundedly
  without a tool call.

## Student impact

A student asks, "In my Chemistry textbook, what's the difference between aldol condensation
and Claisen condensation?" The mentor sees the textbook title in its context but has no
pre-injected chunk content to quote. It either guesses based on topic titles or asks the
student to use the `read_source_content` tool with a specific page — defeating the vision of
an AI that "intelligently processes and integrates material into the broader learning system."

## Steps to reproduce

1. Student uploads a textbook PDF; it is chunked and stored in the knowledge base.
2. Student opens mentor chat and asks a content-specific question: "What did Chapter 5 say
   about reaction mechanisms?"
3. Observe: `MentorContextBuilder.buildContextPrompt()` injects source titles (lines 119-131)
   but no chunk-level content matching "reaction mechanisms." The LLM must either guess or
   invoke `read_source_content` with a guessed page range.

## Expected per vision vs Actual

- **Expected:** The context builder queries a chunk repository / semantic search for passages
  relevant to the active syllabus topics and injects a bounded excerpt ("Top 3 relevant
  chunks from your textbook: ...") into the mentor system prompt, so the LLM can cite pages
  and ground answers without a tool round-trip.
- **Actual:** `buildContextPrompt()` (lines 86-306) injects only `_getSourceInventory()` —
  per-syllabus title lists with counts. No chunk content is fetched or injected.

## Code analysis (file:line)

- `lib/features/mentor/services/mentor_context_builder.dart:108-131` — `_getSourceInventory()`
  returns `List<Source>` (titles, subject IDs, counts); `_appendSourceInventory()` writes title
  lists only.
- `lib/features/mentor/services/mentor_context_builder.dart:86-306` — `buildContextPrompt()`
  has no retrieval step that fetches chunk content from a source chunk repository.
- `lib/core/services/llm_agent/agent_loop.dart` — no search-context injection in the system
  prompt assembly.
- `lib/features/ingestion/data/repositories/source_repository.dart` — `getByStudent` returns
  metadata only; no `search(query)` or `searchChunks(query)` method.

## Solidification criteria

`MentorContextBuilder.buildContextPrompt()` includes a bounded excerpt (e.g. 3 relevant
chunks with source ID + page numbers) fetched via a chunk repository / semantic search API
when the student's active syllabus topics match ingested content. A service test verifies the
context prompt contains chunk excerpts when sources are present and the query matches. The
mentor LLM can cite textbook pages without a separate tool round-trip.
