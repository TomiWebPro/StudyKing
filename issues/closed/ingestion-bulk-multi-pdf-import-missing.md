# Bulk multi-PDF import missing — single-file foreground pipeline blocks year-of-PDFs journey
Status: claimed by sk-solidifier at 2026-10-17T04:34:09Z
## Vision ref

`agent_must_read.md` §11:
> "Students should be able to upload large amounts of study materials such as textbooks, PDFs, notes, question banks, syllabi… The system should intelligently process, organize, classify, validate, and integrate this material."

`docs/vision_next_term.md` §4.1:
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue): PDF/textbook parsing → knowledge base."

## Closeness: MISSING

Single-PDF upload works; bulk ingestion does not exist. The pipeline is foreground-sequential with no bulk queue, so a year of PDFs means hundreds of manual one-by-one uploads with navigation blocked. We are deviating: prep vision demands off-period background work, but ingestion runs on the UI thread.

## Severity

BLOCKER — year-of-PDFs journey impossible at scale.

## Affected area

- Ingestion upload + pipeline throughput

## Description

- File picker is single-file only (`upload_screen.dart:113-131` — `result.files.single.path`, no `allowMultiple:true`).
- `processFullPipeline()` (`content_pipeline.dart:174-514`) is strictly sequential `await` stages (extract→classify→summarize→questions→lesson→deck→flashcards), foreground, no isolate/background/bulk queue.
- Upload screen awaits the pipeline on the UI thread (`upload_screen.dart:345-368`) with `PopScope(canPop: !_isUploading)` blocking navigation; cancel is a cooperative flag only (`content_pipeline.dart:79-82`).
- Dedup is `getAll()` + linear scan per upload (`content_pipeline.dart:137-148`), O(n) per file.
- Chunked fan-out is 3-wide + 500ms sleep (`chunked_content_processor.dart:15-17`); a 100-page PDF (~50 chunks) costs ~17 LLM batches serially, per PDF.

## Student impact

A student with a year of PDFs must upload one file at a time, wait foreground-blocked through the full LLM pipeline per file, and cannot queue overnight prep. 100s of PDFs is practically undoable.

## Steps to reproduce

1. Student collects 50 PDFs for the year.
2. Opens Upload screen → picker allows one file only.
3. Starts upload → navigation blocked until the full sequential pipeline finishes.
4. Repeats 50 times; any 429/timeout forces manual retry from scratch.

## Expected per vision vs Actual

- **Expected:** multi-select PDFs, background/off-period queue (`IdleExecutor`), retry/resume, progress per file, navigation free.
- **Actual:** single-file, foreground-sequential, cooperative-cancel only, no queue, no resume.

## Code analysis (file:line)

- `lib/features/ingestion/presentation/upload_screen.dart:113-131` — single picker, no `allowMultiple`.
- `lib/features/ingestion/presentation/upload_screen.dart:345-368,508-509` — `await pipeline.processFullPipeline` on UI thread + `PopScope` block.
- `lib/features/ingestion/services/content_pipeline.dart:174-514` — sequential stages; `:79-82` cooperative cancel; `:137-148` O(n) dedup scan.
- `lib/features/ingestion/services/chunked_content_processor.dart:15-17,134-157,215-229,291-311` — batch 3 + 500ms pacing.

## Solidification criteria

Student multi-selects 20 PDFs, leaves the app; all 20 process via background queue with per-file progress, retry on 429/timeout, and navigation never blocked. Unit test proves queue ordering + retry; widget test proves multi-pick enqueues N jobs.
