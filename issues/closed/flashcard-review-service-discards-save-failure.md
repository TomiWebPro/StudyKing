# FlashcardReviewService.recordReview discards save failure and reports success

## Severity
High — a failed Hive write silently drops the entire spaced-repetition review (interval, ease factor, mastery) while the caller is told the review was saved.

## Affected area
Flashcards — `lib/features/flashcards/services/flashcard_review_service.dart` (`recordReview`).

## Description
`recordReview` computes the new SR state via `SpacedRepetitionEngine.scheduleReview`, then calls `await _flashcardRepository.save(flashcardId, updated)` and **discards the returned `Future<Result<void>>`**, unconditionally returning `Result.success(null)`:

```dart
await _flashcardRepository.save(flashcardId, updated);
return Result.success(null);
```

`Repository.save` → `Repository.put` catches every exception (including the `StateError` from a not-open box) and returns `Result.failure` — it never throws — so the failure is silently dropped. This is the exact bug class that commit 20fc443 fixed in `FlashcardGenerator.generateFlashcards` ("propagate flashcard save failures instead of masking them as success"), but it remains in the review path.

## Steps to reproduce
1. Open a flashcard review deck for a subject whose flashcards box is not open (e.g. Hive initialization failed or was closed), or make the Hive write fail (disk full / box locked).
2. Grade a card (any grade 0–5).
3. Observe the UI reporting the review as recorded.
4. Restart the app (or reload the deck): the card's `nextReview`, `srDataJson` (repetitions, easeFactor, intervals, lastReview) and `mastery` are unchanged — the review is lost, and the card is due again immediately.

**Expected vs Actual**

- **Expected:** `recordReview` checks `saveResult.isFailure` and returns `Result.failure(saveResult.error)` (logged with `_logger.w`), mirroring `FlashcardGenerator.generateFlashcards` (`flashcard_generator.dart:56-62`).
- **Actual:** any save failure is masked as `Result.success(null)`; SR state is silently lost.

## Code analysis
- `lib/features/flashcards/services/flashcard_review_service.dart:72` — `await _flashcardRepository.save(flashcardId, updated);` result discarded.
- `lib/features/flashcards/services/flashcard_review_service.dart:73` — unconditional `return Result.success(null);`.
- `lib/core/data/repository.dart:63-75` — `save`/`put` return `Result.failure` on error instead of throwing, so the surrounding `try/catch` at `flashcard_review_service.dart:74-77` never fires for save failures.
- `lib/features/flashcards/services/flashcard_generator.dart:56-62` — the correct pattern (checks `saveResult.isFailure`, returns `Result.failure`).

## Suggested approach
Check the save result and propagate it:
```dart
final saveResult = await _flashcardRepository.save(flashcardId, updated);
if (saveResult.isFailure) {
  _logger.w('Failed to persist flashcard review for $flashcardId', saveResult.error);
  return Result.failure(saveResult.error!);
}
return Result.success(null);
```
Add unit tests with a fake `FlashcardRepository` whose `save` returns `Result.failure`, asserting `recordReview` returns `Result.failure` (not success).
