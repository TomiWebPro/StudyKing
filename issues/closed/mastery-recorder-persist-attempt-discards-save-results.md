# MasteryRecorder._persistAttempt discards three save Results — failed attempt/question/mastery writes masked as success

## Severity
Medium-high — answering any practice/exam/focus-inline question can silently lose the attempt record, the question's SM-2 next-review state, and the per-question mastery state, while every caller sees `Result.success`. Same defect class as the recently fixed `StudyTimerService` (commit 61e541b) and `FlashcardReviewService` (commit d45d374).

## Affected area
Practice — `lib/features/practice/services/mastery_recorder.dart` (`_persistAttempt`, reached via public `recordAttempt` and `recordRichAttempt`); callers `lib/features/practice/presentation/screens/practice_session_screen.dart:341`, `lib/features/practice/presentation/screens/exam_session_screen.dart:251`, `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart:163`.

## Description
`MasteryRecorder.recordAttempt` (lines 52-74) delegates to the private `_persistAttempt` (lines 163-246), which performs three repository writes and **discards all three `Result`s** before returning success:

```dart
await _attemptRepo.create(attempt);                                   // line 206 — Result discarded
...
await _questionRepo.save(questionId, updatedQuestion);                // line 224 — Result discarded
...
await _questionMasteryRepo.updateQuestionMasteryState(updatedQM);     // line 238 — Result discarded
...
return Result.success(null);                                          // line 241 — unconditional
```

`Repository.save`/`put`/`create`/`update` catch every exception internally and return `Result.failure` — they never throw (`lib/core/data/repository.dart:67-75`). So the `catch` at lines 242-245 is unreachable for the realistic failure modes (box not open / disk full), and a failed write is silently converted into `Result.success(null)`. Consequences when the questions/attempts/question-mastery boxes are unwritable:

- the `StudentAttempt` is lost from analytics, weekly trend and accuracy stats;
- the question's `nextReview`/`srDataJson` (SM-2 scheduling) is not updated, so due-review scheduling silently reverts on reload;
- the per-question `QuestionMasteryState` is not updated.

`recordRichAttempt` (lines 118-131) checks `_persistAttempt`'s result and would propagate a failure — but `_persistAttempt` never returns one, so the check is dead for storage failures.

## Steps to reproduce
1. Make the attempts/questions/question-mastery Hive box unavailable/failing (box not open, disk full).
2. Answer a question in a practice session, exam session, or focus-mode inline practice.
3. Observe: the answer is accepted and the next question shown (`Result.success`), but after reload the attempt is absent from stats and the question's review schedule is unchanged.

**Expected vs Actual**

- **Expected:** each write's `Result` is checked; on failure `_persistAttempt` logs with `_logger.w` and returns `Result.failure(...)` so `recordAttempt`/`recordRichAttempt` propagate the failure and the UI can surface an error.
- **Actual:** all three write `Result`s are discarded; the method returns `Result.success(null)` regardless of whether anything was persisted.

## Code analysis
- `lib/features/practice/services/mastery_recorder.dart:206` — `await _attemptRepo.create(attempt);` result discarded.
- `lib/features/practice/services/mastery_recorder.dart:224` — `await _questionRepo.save(questionId, updatedQuestion);` result discarded.
- `lib/features/practice/services/mastery_recorder.dart:238` — `await _questionMasteryRepo.updateQuestionMasteryState(updatedQM);` result discarded.
- `lib/features/practice/services/mastery_recorder.dart:241` — unconditional `return Result.success(null);`.
- `lib/features/practice/services/mastery_recorder.dart:242-245` — `catch` only fires for thrown exceptions, which the repositories never throw for Hive errors.
- `lib/features/practice/services/mastery_recorder.dart:52-74` — public `recordAttempt` returns `_persistAttempt`'s result directly, so the masking is user-visible.
- `lib/features/practice/services/mastery_recorder.dart:118-131` — `recordRichAttempt`'s `recordResult.isFailure` check is dead for storage failures.
- `lib/core/data/repository.dart:67-75` — `put`/`create`/`update` return `Result.failure` instead of throwing.
- Callers: `practice_session_screen.dart:341`, `exam_session_screen.dart:251`, `inline_practice_widget.dart:163`.

## Suggested approach
Capture and branch on each `Result` (fail fast on the first failure), e.g.:
```dart
final attemptResult = await _attemptRepo.create(attempt);
if (attemptResult.isFailure) {
  _logger.w('Failed to persist attempt for $questionId', attemptResult.error);
  return Result.failure(attemptResult.error);
}
```
and the same for `_questionRepo.save` (line 224) and `_questionMasteryRepo.updateQuestionMasteryState` (line 238). Add hand-written-fake tests where each repository returns `Result.failure`, asserting `recordAttempt` and `recordRichAttempt` propagate `Result.failure` instead of `Result.success`.
