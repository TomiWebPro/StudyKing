# PracticeSessionService.autoSaveSession discards save Result — failed persist masked as success

## Severity
Medium — a practice session's completion is reported as saved while the session row is missing from Hive; the results screen, history, stats and adherence all treat it as persisted. Same defect class as the recently fixed `StudyTimerService` (commit 61e541b) and `FlashcardReviewService` (commit d45d374), which this service was missed by.

## Affected area
Practice — `lib/features/practice/services/practice_session_service.dart` (`autoSaveSession`); callers `lib/features/practice/presentation/screens/practice_session_screen.dart:430` (`_completeSession`) and `:557` (`_finalizeSession`).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. `autoSaveSession` (lines 64-90) builds a `Session`, awaits `_sessionRepo.save(session.id, session)` at line 84 **discarding the `Future<Result<void>>`**, and returns `Result.success(null)` unconditionally at line 85:

```dart
await _sessionRepo.save(session.id, session);   // Result discarded
return Result.success(null);                     // unconditional success
```

`SessionRepository.save` → `Repository.put` catches every exception internally and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`). Therefore the `catch` at lines 86-89 is unreachable for the realistic failure mode (box not open / disk full / corrupted box), and any write failure is silently converted into success. The practice session then vanishes from history, today's stats and dashboard totals while the results screen and adherence recording proceed as if it had been stored.

The existing test codifies the gap: `practice_session_service_test.dart:218-225` ("handles errors gracefully when session save fails") sets `sessionRepo.shouldThrowOnSave = true` — a *throwing* fake — so only the unreachable `catch` path is exercised; the real `Result.failure` contract is never tested.

## Steps to reproduce
1. Make the sessions Hive box unavailable/failing (box not open, disk full).
2. Complete a practice session (triggers `_completeSession` → `autoSaveSession` at `practice_session_screen.dart:430`).
3. Observe: the session completes normally, results are shown, but no session row exists in history/stats after reload.

**Expected vs Actual**

- **Expected:** the save `Result` is checked; on failure `autoSaveSession` logs with `_logger.w` and returns `Result.failure(saveResult.error)` so the caller can surface an error instead of finalizing.
- **Actual:** save failures are silently dropped and reported as `Result.success(null)`.

## Code analysis
- `lib/features/practice/services/practice_session_service.dart:84` — `await _sessionRepo.save(session.id, session);` result discarded.
- `lib/features/practice/services/practice_session_service.dart:85` — unconditional `return Result.success(null);`.
- `lib/features/practice/services/practice_session_service.dart:86-89` — `catch` only fires for thrown exceptions, which `Repository.save` never throws for Hive errors.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:430` and `:557` — live callers (`_completeSession`, `_finalizeSession`) that proceed to results/adherence regardless.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.
- `test/features/practice/services/practice_session_service_test.dart:218-225` — test uses a throwing fake (`shouldThrowOnSave`) that does not model the real repository contract.
- Sibling precedent (fixed): `lib/features/sessions/services/study_timer_service.dart` (commit 61e541b) and `lib/features/flashcards/services/flashcard_review_service.dart` (commit d45d374) both now branch on the save `Result`.

## Suggested approach
```dart
final saveResult = await _sessionRepo.save(session.id, session);
if (saveResult.isFailure) {
  _logger.w('Failed to auto-save practice session', saveResult.error);
  return Result.failure(saveResult.error);
}
return Result.success(null);
```
Add a test with a hand-written fake whose `save` returns `Result.failure` (matching the real `Repository` contract), asserting `autoSaveSession` propagates the failure.
