# ingest_pdf_to_kb Parses Chunks Then Discards Them — Knowledge Base Never Grows
Status: claimed by opencode-vision-solidifier at 2026-11-18T02:12:08Z
**Vision ref:** `agent_must_read.md` §9 (structured knowledge system: content, questions, attempts; AI material must be integrated and validated) and `vision_next_term.md` §4.1 ("PDF/textbook parsing → knowledge base (chunk → embed → link to topics/syllabi)") + §4.3 (`IngestPdfToKbTool` as the off-period prep tool that must make prepared material durable).

**Closeness:** FRAGILE — the prep tool exists, is registered in `llm_agent_providers.dart`, is budget/device-gated, and spends real LLM tokens to parse `textContent` into `{heading, content}` chunks. But `execute()` returns only `chunkCount`; the parsed chunks are dropped on the floor. No `Source` is created, so no chunk text, subject/topic link, or page provenance reaches `SourceRepository`. The mentor's `search_sources` tool and proactive `_loadSourceExcerpts` RAG can therefore never retrieve any material ingested through this path. We are drifting from the "knowledge base" thesis while still paying for the parse.

**Severity:** major

**Affected area:** Ingestion / mentor prep toolbox (`lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart`), source knowledge base (`SourceRepository`).

**Description:** `IngestPdfToKbTool._parseText()` produces `List<Map<String, String>>` chunks and `execute()` reports `chunkCount`, but never persists them. The only durable knowledge-base writer today is `ContentPipeline.processFullPipeline()` for the upload path; the agent-invoked prep path (the one named in `vision_next_term.md` §4.3) leaves no artefact.

**Student impact:** A student asks the mentor to ingest a chapter/notes excerpt; the mentor spends tokens and replies "done", but later asking "what did my notes say about aldol condensation?" returns nothing — the material was silently discarded. Prepared-token spend produces zero durable learning asset, violating the prep-heavy token principle (§4). There is also no provenance for lessons/questions/embeddings to draw on, despite the tool's own doc comment claiming chunks are stored "so that later lessons, questions, and embeddings can draw on pre-parsed material".

**Steps to reproduce (student journey):**
1. Open Mentor, paste a textbook excerpt ("Nucleophilic addition … aldol condensation …") and ask the mentor to ingest it.
2. Mentor invokes `ingest_pdf_to_kb` → returns `success: true, chunkCount: N`.
3. Ask the mentor "Where do my notes discuss aldol condensation?" or call `search_sources`.
4. No matching chunk is returned because no `Source` with `chunks` was persisted.

**Expected per vision vs Actual in code:**
- Expected: parsed chunks become a persisted `Source` with `chunks`, `extractedText`, `subjectId`/`topicId` links, `studentId`, and `processingStatus: completed`, retrievable by `SourceRepository.searchChunks`.
- Actual: `IngestPdfToKbTool.execute()` returns `{'success': ..., 'chunkCount': ..., 'subjectId': ..., 'topicId': ...}` and nothing is saved (`ingest_pdf_to_kb_tool.dart:139-149`); `_parseText()` result is only counted (`ingest_pdf_to_kb_tool.dart:174-207`).

**Code analysis (file:line):**
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:9-12` — doc comment claims chunks feed later lessons/questions/embeddings.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:139-149` — success path returns `chunkCount` only.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:191-230` — `_parseChunks` builds maps that are discarded after counting.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:30-46` — no `SourceRepository`/student identity injected.
- `lib/core/providers/llm_agent_providers.dart:270-277` — tool registered without source persistence dependency.
- `lib/features/ingestion/data/repositories/source_repository.dart:108-176` — retrieval reads persisted `Source.chunks`; nothing from this tool ever appears here.

**Solidification criteria (student terms):**
1. After the mentor ingests an excerpt, `search_sources` / mentor RAG returns its chunks with source title, heading and (when available) page provenance — i.e. the student can ask about the material and have the mentor quote it.
2. The persisted artefact carries subject/topic links and student ownership, so multi-syllabus retrieval stays scoped.
3. A save failure is surfaced as tool failure (`success: false` + error), never a false "done".
4. Unit test proves chunks are persisted (fake `SourceRepository` receives a `Source` whose parsed chunks contain the LLM headings/content) and that a repository failure does not report success; `flutter analyze` + affected `flutter test` clean.
