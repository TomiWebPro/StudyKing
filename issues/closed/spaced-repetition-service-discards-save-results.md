# `SpacedRepetitionService.updateNextReviewDate` / `removeDueQuestions` discard save/delete `Result` — SR-2 state writes masked as success

## Severity
Medium — the SM-2 next-review date and serialized SR state are computed but never persisted on write failure, and the service returns `Result.success`; the question will be re-scheduled incorrectly after restart and the failure is invisible to callers.

## Affected area
Practice / spaced repetition — `lib/features/practice/services/spaced_repetition_service.dart` (`updateNextReviewDate`, `removeDueQuestions`); downstream `lib/features/practice/services/practice_session_service.dart:53-62` (`updateNextReview`).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* Both methods return `Result` but discard the `Result` of the underlying repository write:

- `updateNextReviewDate` (lines 95-124): `await _questionRepo.save(questionId, updated);` at line 117 — the `Future<Result<void>>` is dropped, then line 119 returns `Result.success(null)` unconditionally.
- `removeDueQuestions` (lines 227-235): `await _questionRepo.delete(questionId);` at line 229 — the `Future<Result<void>>` is dropped, then line 230 returns `Result.success(null)` unconditionally.

`Repository.save`/`delete` (`lib/core/data/repository.dart:63-75,97-105`) catch internally and return `Result.failure` — they never throw — so a failed write (questions box not open / disk full / corrupted) is silently masked as success. The computed `nextReview` and `srDataJson` exist only in memory: the question keeps its old (or null) `nextReview` on disk, so after restart it is either immediately due again or never scheduled, with no log entry.

The deprecated caller `PracticeSessionService.updateNextReview` (`practice_session_service.dart:53-62`) awaits `updateNextReviewDate` and returns success without inspecting it, propagating the masked failure to the practice session UI.

Note the closed issues `flashcard-generator-masks-save-failures.md` and `flashcard-review-service-discards-save-failure.md` fixed the same pattern in the flashcards feature; the spaced-repetition service was not in their scope.

## Steps to reproduce
1. Make the `questions` Hive box unwritable (box not open / disk full) so `Repository.put` returns `Result.failure`.
2. Answer a question through the deprecated `PracticeSessionService.updateNextReview` path (or call `SpacedRepetitionService.updateNextReviewDate('q', 0.9)` directly).
3. Observe: the call returns `Result.success`, but the question's persisted `nextReview`/`srDataJson` is unchanged; no warning is logged for the dropped write.

**Expected vs Actual**

- **Expected:** the save/delete `Result` is checked; on `isFailure` the method logs with `_logger.w` and returns `Result.failure(saveResult.error)`.
- **Actual:** write failures are silently dropped and `Result.success` is returned.

## Code analysis
- `lib/features/practice/services/spaced_repetition_service.dart:117` — `await _questionRepo.save(questionId, updated);` result discarded.
- `lib/features/practice/services/spaced_repetition_service.dart:119` — unconditional `return Result.success(null);`.
- `lib/features/practice/services/spaced_repetition_service.dart:229` — `await _questionRepo.delete(questionId);` result discarded.
- `lib/features/practice/services/spaced_repetition_service.dart:230` — unconditional `return Result.success(null);`.
- `lib/core/data/repository.dart:63-75,97-105` — `save`/`delete` return `Future<Result<void>>` and never throw.
- `lib/features/practice/services/practice_session_service.dart:56` — caller propagates the masked success.

## Suggested approach
```dart
final saveResult = await _questionRepo.save(questionId, updated);
if (saveResult.isFailure) {
  _logger.w('Failed to persist next-review date for $questionId', saveResult.error);
  return Result.failure(saveResult.error!);
}
return Result.success(null);
```
and analogously for `removeDueQuestions` (`delete`). Add unit tests with a fake `QuestionRepository` whose `save`/`delete` return `Result.failure`, asserting both methods propagate the failure instead of returning success.
