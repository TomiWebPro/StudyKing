# Ingestion has no file-size/token ceiling — full-RAM reads, silent chunk drops, warnings-only validation
Status: claimed by sk-vision-solidifier at 2026-10-20T01:09:16Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §9:
> "AI-generated content should not be blindly trusted; correctness, consistency, and usefulness should be continuously validated and improved."

## Closeness: FRAGILE

Single small PDFs ingest fine; large/scanned PDFs fail silently or OOM-risk. Per-chunk LLM failures are swallowed into empty strings/arrays while the pipeline still marks `completed`. Validation logs warnings but never blocks. We are drifting: correctness mandate is a stub at scale.

## Severity

Major — large-PDF robustness + trust broken.

## Affected area

- Ingestion extraction + validation

## Description

- Whole file in RAM: `document_extractor.dart:104` `file.readAsBytesSync()` + `utf8.decode(bytes)`; `pdf_extractor.dart:62,122-123` `await file.readAsBytes()` + `String.fromCharCodes(bytes)`. No `maxBytes`/`maxChars`/token limit anywhere in the file.
- Only guard is page-tree depth >64 (`pdf_extractor.dart:204-207`).
- Scanned PDF → `Result.failure('no_text_found… OCR not available')` (`pdf_extractor.dart:87-91`), no fallback path.
- Per-chunk failures swallowed: `_classifyChunk:190-192` → `''`, `_summarizeChunk:278-281` → `''`, `_generateQuestionsForChunk:338-341` → `[]`; pipeline still marks `completed` with 0 questions (`content_pipeline.dart:409-428,489-496`). No retry/backoff (only 500ms pacing).
- `_validateGeneratedQuestions` (`content_pipeline.dart:416-422,560-569`) returns warnings logged at `.w`, never blocks; no factuality/hallucination check; applies only to the upload path.

## Student impact

A student uploading a big textbook gets partial/empty question sets marked "completed" with no signal; scanned PDFs hard-fail; large files risk jank/OOM. AI content is trusted by default despite the vision mandate.

## Steps to reproduce

1. Upload a 300-page PDF (or scanned PDF with no text layer).
2. Observe full-RAM decode, ~100 chunks × 3-wide LLM batches foreground.
3. One chunk 429s → `[]`, pipeline completes with 0 questions and only a `.w` log.
4. Scanned PDF → `no_text_found` failure, no OCR fallback offered.

## Expected per vision vs Actual

- **Expected:** size/token ceiling + truncation policy, OCR fallback, per-chunk retry with backoff, validation gate marking `ai-generated + validation status`, partial-failure surfacing.
- **Actual:** unbounded RAM reads, silent drops, warnings-only validation, scanned-PDF dead end.

## Code analysis (file:line)

- `lib/features/ingestion/services/document_extractor.dart:99-182` esp. `:104` sync full read.
- `lib/core/data/extraction/pdf_extractor.dart:62,87-91,122-123,204-207`.
- `lib/features/ingestion/services/chunked_content_processor.dart:190-192,278-281,338-341,346-352`.
- `lib/features/ingestion/services/content_pipeline.dart:409-428,489-496,560-569`.

## Solidification criteria

Uploading a 200MB/500-page PDF truncates per policy with a user-visible note; scanned PDF routes to OCR or explains why not; chunk 429 retries with backoff and surfaces partial failure; validation status (`pending/approved`) stored on generated questions per `vision_next_term.md` §4.3; tests prove ceiling + retry + gate.
