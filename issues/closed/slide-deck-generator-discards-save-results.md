# `SlideDeckGenerator.generateSlideDeck` discards `LessonRepository.create()`'s `Result` — failed slide-deck writes masked as success
Status: claimed by ling-agent at 2026-10-12T00:02:48Z

## Severity
Medium — a failed Hive write of every generated chapter (and the table of contents) is swallowed; the service reports success and the ingestion pipeline logs "slide deck generated" even though no lesson was persisted.

## Affected area
Lessons — `lib/features/lessons/services/slide_deck_generator.dart` (`generateSlideDeck`); caller `lib/features/ingestion/services/content_pipeline.dart:412-419`.

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* The method does return `Result`, but it **discards the `Result` returned by `_lessonRepository.create(...)`** in three places and unconditionally returns `Result.success`:

- Single-chapter fallback path: the chapter loop (`slide_deck_generator.dart:78-83`) logs a warning on `createResult.isFailure` but continues, and the TOC save (`:84-87`) is likewise discarded.
- Main path: the chapter loop (`:113-118`) and the TOC save (`:120-123`) discard `createResult`.
- `:125` returns `Result.success([tocLesson, ...chapters])` regardless of write outcome.

`LessonRepository.create` (`lib/features/lessons/data/repositories/lesson_repository.dart:16-24`) returns `Future<Result<void>>` and never throws (`super.save` → `Repository.put` at `lib/core/data/repository.dart:67-75` catches internally and returns `Result.failure`). So when the `lessons` box is unwritable (not open / disk full / corrupted), every chapter write fails silently: the method returns success, the returned `Lesson` objects exist only in memory, and they are absent from the repository (gone on restart / never shown in the lesson list).

The production caller makes this user-visible: `content_pipeline.dart:412` awaits `generateSlideDeck(...)` **without checking the result** and logs `'Stage 6 complete: slide deck generated from source'` (`:419`) unconditionally, then the pipeline reports `ProcessingStatus.completed` (`:444-445`) — the user sees a successful ingestion while the slide deck was never saved.

Contrast `LessonAgentService.generateLesson` (`lib/features/lessons/services/lesson_agent_service.dart:57-61`), which correctly checks `createResult.isFailure` and returns `null` — the sibling service handles this correctly; `SlideDeckGenerator` does not.

## Steps to reproduce
1. Make the `lessons` Hive box unwritable (box closed/corrupted, or disk full) so `Repository.put` returns `Result.failure`.
2. Ingest a source with `generateSlideDecks: true` (or call `SlideDeckGenerator.generateSlideDeck` directly).
3. Observe: the pipeline completes with status `completed` and logs "Stage 6 complete", but `LessonRepository.getBySubject` returns no new lessons.

**Expected vs Actual**

- **Expected:** `generateSlideDeck` checks each `create` `Result`; on failure it logs with `_logger.w` and returns `Result.failure` (or skips only the failed writes and reports which persisted). `content_pipeline` checks the returned `Result` before logging completion.
- **Actual:** write failures are logged at warning level but the method still returns `Result.success`; the pipeline discards the result entirely and reports success.

## Code analysis
- `lib/features/lessons/services/slide_deck_generator.dart:78-83` — single-chapter loop: `final createResult = await _lessonRepository.create(chapter); if (createResult.isFailure) { _logger.w(...); }` — failure logged but not propagated.
- `lib/features/lessons/services/slide_deck_generator.dart:84-87` — TOC `create` result discarded.
- `lib/features/lessons/services/slide_deck_generator.dart:113-118` — main chapter loop: same discard.
- `lib/features/lessons/services/slide_deck_generator.dart:120-123` — TOC `create` result discarded.
- `lib/features/lessons/services/slide_deck_generator.dart:125` — `return Result.success([tocLesson, ...chapters]);` unconditional.
- `lib/features/lessons/data/repositories/lesson_repository.dart:16-24` — `create` returns `Future<Result<void>>` and never throws.
- `lib/core/data/repository.dart:67-75` — `put` catches internally, returns `Result.failure`.
- `lib/features/ingestion/services/content_pipeline.dart:412-419` — caller discards the `Result` and logs completion unconditionally.
- Contrast: `lib/features/lessons/services/lesson_agent_service.dart:57-61` — correct `isFailure` handling.

## Suggested approach
In `generateSlideDeck`, branch on each `createResult.isFailure`: log with `_logger.w` and return `Result.failure(createResult.error)` (or collect failures and fail if any write failed). In `content_pipeline.dart:412`, capture the returned `Result` and only log "Stage 6 complete" / mark progress `completed` when it `isSuccess`. Add a unit test with a fake `LessonRepository` whose `create` returns `Result.failure`, asserting `generateSlideDeck` propagates the failure instead of returning success.
