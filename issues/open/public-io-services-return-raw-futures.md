# Public I/O services return raw futures instead of `Result` (extractor, transcription, lesson gen, LTM, onboarding)

Status: open

## Severity
Major — callers cannot pattern-match failures; unexpected throws escape as unhandled async exceptions.

## Audit source
Read-only code audit, error handling (Dec 2026).

## Affected area
- `lib/features/ingestion/services/document_extractor.dart:83-87` — `Future<ExtractionResult> extractText({...})` (PDF reads, image/video/audio extraction, URL detection).
- `lib/core/data/extraction/transcription_pipeline.dart:37-40` — `Future<TranscriptionResult> transcribe({...})` (YouTube fetch, file I/O, chunked ASR/LLM transcription).
- `lib/features/lessons/services/lesson_agent_service.dart:36-43` and `:339` — `Future<Lesson?> generateLesson({...})` / `generateLessonFromSource` (LLM + Hive writes); `null` conflates generation failure, persist failure, and "no lesson".
- `lib/core/services/long_term_memory.dart:35,39,50,59,164,180,218` — `rememberFact`, `generateAndStoreSummary`, `buildMemoryContext` (Hive + network). `generateAndStoreSummary` even swallows LLM failure into `return ''`, indistinguishable from an empty summary.
- `lib/features/onboarding/services/onboarding_storage.dart:5-8` — `OnboardingStorage` interface bakes raw `Future<bool>/Future<void>` in, so no implementation can ever report failure; `HiveOnboardingStorage` swallows I/O errors into `defaultValue`/void.

## How to resolve
1. `extractText` → `Future<Result<ExtractionResult>>` via `Result.capture(..., context: 'DocumentExtractor.extractText')`, keeping the `ExtractionResult.errorMessage` domain for expected "no content" cases.
2. `transcribe` → `Future<Result<TranscriptionResult>>` via `Result.capture`, preserving the sentinel `extractionMethod` values (`file_not_found`, `youtube_no_transcript`) as `Success` payloads, `Failure` only for unexpected exceptions.
3. `generateLesson`/`generateLessonFromSource` → `Future<Result<Lesson?>>` (or non-nullable `Result<Lesson>`), mapping `createResult.isFailure` to `Result.failure` instead of `null`.
4. LTM methods → `Future<Result<...>>` with `Result.capture`; `generateAndStoreSummary` must return `Result.failure(result.error)` instead of `''` on LLM failure.
5. `OnboardingStorage` contract → `Future<Result<bool>> getBool` / `Future<Result<void>> setBool`; keep current logging, return `Result.failure` on catch instead of silently defaulting.
6. Migrate callers one service at a time (LTM first — widest blast radius via mentor/chat paths); add failure-path tests per service.

## Acceptance criteria
- [ ] Each listed public method returns `Result`; no raw-future I/O entry points remain in these files.
- [ ] Failure-path tests for each; full `flutter test` passes; `flutter analyze` clean.

## Related findings
`rethrow-inside-result-capture-session-and-exam`, `throw-in-ui-handlers-and-unsafe-null-asserts`.
