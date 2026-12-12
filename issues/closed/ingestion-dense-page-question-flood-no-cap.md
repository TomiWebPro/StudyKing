# Dense-page question flood — no per-chunk/per-source cap, literal-only dedup, unbounded fallback
Status: claimed by sk-solidifier at 2026-10-18T10:52:04Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §13:
> "questions should be organized, categorized, linked to sources/topics/syllabi, expanded through generated variants, and used to measure understanding"

`agent_must_read.md` §9:
> "AI-generated content should not be blindly trusted; correctness, consistency, and usefulness should be continuously validated and improved."

## Closeness: FRAGILE

Single clean pages generate fine; a dense math-textbook page with 500+ questions cooks the pipeline. The prompt asks 3–5 new + "extract any existing", but nothing enforces it — whatever the LLM returns is persisted. Dedup is literal-only. The error fallback makes it worse by joining all chunks into one unbounded call.

## Severity

BLOCKER — dense textbook ingestion unusable; token blowup + bank flood.

## Affected area

- `lib/features/ingestion/services/chunked_content_processor.dart`
- `lib/features/ingestion/services/content_pipeline.dart`
- `lib/l10n/app_en.arb`

## Description

- Prompt asks 3–5 new + extract-existing (`app_en.arb:5527`, called per chunk at `chunked_content_processor.dart:323`), but `generateQuestionsFromChunks:284-314` loops all chunks with no `take(n)`/max/break, `_generateQuestionsForChunk:316-342` returns whatever parsed, `_generateQuestionsChunked` (`content_pipeline.dart:640-721`) persists every survivor. No per-chunk or per-source maximum.
- No token/output budget on the question path: input bound is `_maxCharsPerChunk=3000` (`:15`), no `maxTokens`/truncate; single-chunk path `_generateQuestions:915-928` sends full content unbounded.
- Error fallback worsens it: `content_pipeline.dart:709-710` joins all chunk texts into one giant single call.
- Dedup is `seenTexts` normalized-exact only (`content_pipeline.dart:658-668`, `normalized=trim().toLowerCase()` in `string_extensions.dart:1-3`). Reworded math variants pass as new.
- `QuestionParser` (`chunked_content_processor.dart:375-396`, duplicated at `content_pipeline.dart:1028-1045`) strips fences + `jsonDecode`, no size/schema cap; `_isValidGeneratedQuestion:982-1026` requires text+answer+explanation but a dense-page dump with explanations passes.

## Student impact

Student OCRs a whole book chapter with 500 questions on one page and asks for questions: the LLM returns hundreds of objects in one response (tokens explode), all persisted into the bank with only literal-duplicate filtering. Bank floods, prep budget burns, review becomes noise.

## Steps to reproduce

1. Upload a dense math-textbook page (500 exercises, one chunk).
2. Run pipeline with `generateQuestions=true`.
3. Observe one prompt returning ~500 objects, all persisted (minus literal dupes); multi-chunk book multiplies to N×500.

## Expected per vision vs Actual

- **Expected:** `maxQuestionsPerChunk` + `maxQuestionsPerSource` enforced (parser clamp + early break), token estimate/truncation, semantic/near-duplicate dedup, "extract existing vs generate new" split with separate caps.
- **Actual:** prompt-level suggestion only; unbounded persist; literal-only dedup; unbounded fallback join.

## Code analysis (file:line)

- `lib/l10n/app_en.arb:5527` prompt text; `lib/l10n/app_es.arb:5519`.
- `lib/features/ingestion/services/chunked_content_processor.dart:15,25-97,284-342,375-396`.
- `lib/features/ingestion/services/content_pipeline.dart:640-721,709-710,915-980,982-1045`.
- `lib/core/utils/string_extensions.dart:1-3`; `lib/features/ingestion/services/document_extractor.dart:1279-1282` `estimateChunkCount` exists but unused by pipeline.

## Solidification criteria

Dense page yields at most K questions per chunk and M per source (documented caps), overflow queued as follow-up prep tasks with budget attribution; near-duplicate variants collapsed; test feeds a 500-question chunk and asserts capped persist + overflow queued, plus fallback path truncation test.
