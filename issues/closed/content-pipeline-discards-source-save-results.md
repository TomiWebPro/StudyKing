# `ContentPipeline` discards `SourceRepository.save/create()`'s `Result` at ~10 call sites — pipeline stages and final status silently unpersisted
Status: claimed by ling-fix-agent at 2026-10-12T01:36:56Z

## Severity
Medium-high — `processUpload` returns `Result.success(source)` with a source that was never written to Hive, and every pipeline stage's progress (extraction, classification, summary, questions, completion) can be silently dropped, so a "successful" ingestion leaves no durable record and later stages/reloads operate on stale or missing data.

## Affected area
Ingestion — `lib/features/ingestion/services/content_pipeline.dart` (`processUpload` line 117; `processFullPipeline` lines 218, 220, 245, 288, 301, 327, 371, 438, 446; error-path save line 458).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. `SourceRepository.save/create` return `Future<Result<void>>` and `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure` — it never throws. The pipeline awaits these calls discarding the results, inside `try/catch` blocks whose `catch` is therefore dead code for write failures:

- `processUpload` (line 82): `await _sourceRepository.create(source);` (line 117) discarded, then `return Result.success(source)` (line 119) — the caller (`content_library_screen.dart`) shows the source and navigates to its detail page, but the source does not exist in Hive after reload.
- `processFullPipeline` (line 167): the initial save/create (lines 218/220), every stage-completion save (245, 288, 301, 327, 371, 438), and the final "completed" save (line 446, immediately before `return Result.success(updated)` at line 448) are all discarded. If the final save fails, the pipeline reports success while the source keeps a non-completed status (e.g. `generatingQuestions`) in Hive.
- Error path (line 458): the "failed" status save is discarded too (the inner `catch (e2)` at 459-461 only fires for thrown exceptions, not for `Result.failure`), so even the failure marker may not persist.

The open `content-pipeline-hardcoded-user-facing-english.md` issue covers only the hardcoded user-facing strings in this file, not the discarded write results.

## Steps to reproduce
1. Make the sources Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. Upload any content (`processUpload`): observe the UI reports the source created and opens its detail page, but after reload the source is gone.
3. Process a full pipeline (`processFullPipeline`) with the box failing only on the final write: observe "Pipeline complete" progress and a success `Result`, but the stored source still shows a mid-pipeline status (e.g. `generatingQuestions`) and no summary/questions are linked.

**Expected vs Actual**

- **Expected:** each save `Result` is checked; on failure the error is logged (`_logger.w`) and the pipeline returns `Result.failure` (or records the failed stage), so the UI shows the ingestion error instead of success.
- **Actual:** write failures are silent; `Result.success` is returned with data that was never persisted (or with a stale persisted status).

## Code analysis
- `lib/features/ingestion/services/content_pipeline.dart:117` — `await _sourceRepository.create(source);` in `processUpload`, result discarded; `return Result.success(source)` at line 119.
- `lib/features/ingestion/services/content_pipeline.dart:218,220` — initial save/create in `processFullPipeline`, discarded.
- `lib/features/ingestion/services/content_pipeline.dart:245,288,301,327,371,438` — per-stage saves, discarded.
- `lib/features/ingestion/services/content_pipeline.dart:446` — final "completed" save, discarded; `return Result.success(updated)` at line 448.
- `lib/features/ingestion/services/content_pipeline.dart:458` — error-path "failed" status save, discarded.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing, making the surrounding `catch` blocks unreachable for write failures.

## Suggested approach
Check each `save`/`create` `Result` (a small private helper like `Future<Result<void>> _persist(Source s)` that logs and propagates would avoid repeating the pattern at 10 sites). On failure, log with `_logger.w` and return `Result.failure(...)` from `processUpload`/`processFullPipeline` so the UI surfaces the ingestion error; at minimum, the final save (line 446) must gate the `Result.success` return.
