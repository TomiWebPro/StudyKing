# FlashcardGenerator reports success even when card saves fail

**Severity:** medium
**Affected area:** Flashcards — `lib/features/flashcards/services/flashcard_generator.dart`; caller `lib/features/ingestion/services/content_pipeline.dart`
**Reported by:** codebase audit

## Description

`FlashcardGenerator.generateFlashcards()` saves each parsed card in a loop but discards every `create()` result: failures only affect an unused `savedIds` list used for a debug log, and the method unconditionally returns `Result.success(flashcards)` with the **full** parsed list — including cards that were never persisted. Callers therefore believe the flashcards were saved when they (partially or fully) were not.

This is inconsistent with the sibling generators in the same feature: `ConceptMapGenerator.generateConceptMap()` and `StudyGuideGenerator.generateStudyGuide()` both check `saveResult.isFailure` and propagate the failure. It also matches the "mask failed result as success" anti-pattern the codebase has been fixing elsewhere.

## Steps to reproduce

1. Configure `FlashcardRepository` so `create()` fails (e.g. the `flashcards` Hive box cannot be opened/written — box-not-open throws inside `Repository.put` are captured and returned as `Result.failure`).
2. Run `generateFlashcards(content: ..., sourceId: ..., topicId: ..., subjectId: ..., modelId: ...)`.
3. Inspect the returned `Result` and the persisted box contents.

**Expected vs Actual**

- **Expected:** a `Result.failure` (or at minimum a success carrying only the cards that were actually saved) when repository saves fail, mirroring `ConceptMapGenerator`/`StudyGuideGenerator`.
- **Actual:** `Result.success` containing all parsed cards; `content_pipeline.dart` then records every card id in `source.generatedFlashcardIds` and saves the source, linking to cards that do not exist in the box.

## Code analysis

- `lib/features/flashcards/services/flashcard_generator.dart:56-65` — the save loop:
  ```dart
  final savedIds = <String>[];
  for (final card in flashcards) {
    final saveResult = await _flashcardRepository.create(card);
    if (saveResult.isSuccess) {
      savedIds.add(card.id);
    }
  }
  _logger.d('Generated ${savedIds.length} flashcards for source $sourceId');
  return Result.success(flashcards);
  ```
  `saveResult.isFailure` is never handled; `savedIds` is only used for the log line; the returned list is `flashcards` (all parsed cards), not the saved subset.
- `lib/features/ingestion/services/content_pipeline.dart:427-439` — the caller trusts `flashcardResult.isSuccess` and persists `generatedFlashcardIds` from `flashcardResult.data!`, so a failed save silently corrupts the source's flashcard references.
- `lib/features/flashcards/services/concept_map_generator.dart:57-61` and `lib/features/flashcards/services/study_guide_generator.dart:59-63` — correct reference implementations that propagate save failures.

## Suggested approach

Propagate save failures like the sibling generators: if any `create()` fails, log with `_logger.w` and return `Result.failure(saveResult.error!)` (or, if partial success is desired, return only the saved subset and log the skipped ids). Add a unit test in `test/features/flashcards/services/flashcard_generator_test.dart` with a hand-written fake `FlashcardRepository` whose `create` returns `Result.failure`, asserting `generateFlashcards` does not return a success containing unsaved cards.
