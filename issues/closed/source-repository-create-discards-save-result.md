# `SourceRepository.create` returns `Future<void>` and discards `save()`'s `Result` — failed writes masked as success
Status: claimed by opencode-agent at 2026-10-11T23:38:08Z

## Severity
Medium — a failed Hive write is silently swallowed and reported to the user as a successful upload; violates the `Result<T>` convention.

## Affected area
Ingestion — `lib/features/ingestion/data/repositories/source_repository.dart` (`create`); caller `lib/features/ingestion/services/content_pipeline.dart` (`processUpload` and the per-stage `save` calls).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."*
`SourceRepository.create` (lines 21-24) returns `Future<void>` and discards the `Future<Result<void>>` returned by `Repository.save` (`lib/core/data/repository.dart:63-65`, which delegates to `put` at `:67-75`). Because `save`/`put` **never throw** — they catch internally and return `Result.failure` — a failed Hive write is swallowed: `create` returns normally and its caller has no way to detect the failure.

The primary caller, `ContentPipeline.processUpload`, awaits `create`, logs `"Source saved"`, and returns `Result.success(source)` **unconditionally** (`content_pipeline.dart:117-119`). So a failed persist is reported to the UI as a successful upload, and the pipeline proceeds to extract / classify / generate for a source that was never saved. The same discard recurs at the per-stage `await _sourceRepository.save(...)` calls (`content_pipeline.dart:218`, `:245`, `:288`, `:446`), whose `Result` is also dropped — a mid-pipeline write failure does not stop the pipeline or surface an error.

This is the **write-method** counterpart of the closed `ingestion-repo-read-methods-raw-future.md` issue, which fixed only the *read* methods (`getBySubject`/`getByTopic`/`getByStudent`/`getByType`/`getByStatus`); `create` (a write) was never in that issue's scope.

## Steps to reproduce
1. Make the `sources` Hive box unwritable (e.g. box closed/corrupted, or disk full) so `Repository.put` returns `Result.failure`.
2. Upload any content on the Upload screen (triggers `processUpload` → `create`).
3. Observe the upload is reported as successful and the pipeline continues processing.

**Expected vs Actual**

- **Expected:** `Future<Result<void>>`; `processUpload` propagates the failure (`Result.failure`) and the UI shows an error/retry instead of success.
- **Actual:** `Future<void>`; write failures are silently dropped and reported as success, and the pipeline keeps running on an unpersisted source.

## Code analysis
- `lib/features/ingestion/data/repositories/source_repository.dart:21-24` — `create` returns `Future<void>` and discards `save(source.id, source)`'s `Future<Result<void>>`.
- `lib/core/data/repository.dart:63-75` — `save`/`put` return `Future<Result<void>>` and never throw (catch → `Result.failure`).
- `lib/features/ingestion/services/content_pipeline.dart:117-119` — `processUpload`: `await _sourceRepository.create(source)` then `return Result.success(source)` regardless of write outcome.
- `lib/features/ingestion/services/content_pipeline.dart:218,245,288,446` — direct `await _sourceRepository.save(...)` calls whose `Result` is discarded (same defect class, same file).
- `issues/closed/ingestion-repo-read-methods-raw-future.md` — fixed the read methods only; `create` is a write and out of its scope.

## Suggested approach
Change `create` to `Future<Result<void>>`:
```dart
Future<Result<void>> create(Source source) async {
  await _ensureReady();
  final r = await save(source.id, source);
  if (r.isFailure) _logger.w('Failed to create source ${source.id}', r.error);
  return r;
}
```
Update `ContentPipeline.processUpload` (line 117) and the per-stage `save` calls (218/245/288/446) to branch on `isFailure` and return `Result.failure(...)` (with `_logger.w`) so the upload UI surfaces the error. Add a unit test with a `Repository` whose `save` returns `Result.failure`, asserting `create` propagates the failure and `processUpload` returns `Result.failure` instead of `Result.success`.
