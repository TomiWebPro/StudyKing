# FocusPracticeService.startPracticeSession discards save Result — failed session start masked as success
Status: claimed by opencode-agent at 2026-10-11T18:25:33Z

## Severity
Low — latent (no production caller yet; only provider wiring and tests), but a public service method that masks a failed session persist as `Result.success`, violating the `Result<T>` convention. If a caller is added, a failed Hive write would be reported as a started session.

## Affected area
Focus mode — `lib/features/focus_mode/services/focus_practice_service.dart` (`startPracticeSession`)

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* `startPracticeSession` creates a `Session` and persists it, discarding the `Future<Result<void>>` from `SessionRepository.save`:

```dart
await _sessionRepository.save(session.id, session);
return Result.success(session);
```

`SessionRepository.save` → `Repository.put` catches every exception and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`). Therefore the `catch` block at `:164-167` is unreachable for the realistic failure mode (box not open / disk full), and any write failure is silently converted into `Result.success(session)`. A caller would treat the session as started and persisted when it was never stored (it would vanish from history and from today's stats).

The sibling method `endPracticeSession` (`:170-189`) correctly checks the save result — `startPracticeSession` is the outlier. This matches the exact defect class of the open `flashcard-review-service-discards-save-failure.md` and `badge-repository-create-discards-save-result.md` issues; neither covers `focus_practice_service.dart`. The closed scanner issue `scanner-public-methods-return-raw-types.md` listed this file for its raw public return types only, not for the discarded save result inside `startPracticeSession`.

The existing test also codifies the defect and does not model the real repository contract: `focus_practice_service_test.dart:506-516` ("startPracticeSession returns session even when save fails") sets `fakeSessionRepo.shouldThrow = true` — a *throwing* fake — whereas the real `Repository.put` returns `Result.failure` instead of throwing, so the real failure path (success-with-discarded-failure) is never exercised.

## Steps to reproduce
1. Obtain a `FocusPracticeService` whose `SessionRepository` sessions box is not open (or failing).
2. Call `await service.startPracticeSession(studentId: 'student-1')`.
3. Observe: the returned `Result` is a success carrying a `Session`, but no session row exists in the sessions box.

**Expected vs Actual**

- **Expected:** the save `Result` is checked; on failure the method returns `Result.failure(saveResult.error)` (logged with `_logger.w`), mirroring `endPracticeSession` (`:179-183`) and `StudyTimerService.startSession` (`study_timer_service.dart:154-159`).
- **Actual:** save failures are silently dropped and reported as `Result.success(session)`.

## Code analysis
- `lib/features/focus_mode/services/focus_practice_service.dart:154-163` — builds the `Session`, then `await _sessionRepository.save(session.id, session);` (result discarded) and unconditional `return Result.success(session);`.
- `lib/features/focus_mode/services/focus_practice_service.dart:164-167` — `catch` only fires if `save` throws, which the real repository never does.
- `lib/features/focus_mode/services/focus_practice_service.dart:179-183` — `endPracticeSession` correctly branches on `saveResult.isFailure` (the pattern to mirror).
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.
- `test/features/focus_mode/services/focus_practice_service_test.dart:506-516` — test asserts the buggy behavior using a throwing fake that does not match the real `Repository` contract.

## Suggested approach
```dart
final saveResult = await _sessionRepository.save(session.id, session);
if (saveResult.isFailure) {
  _logger.w('Failed to persist started practice session', saveResult.error);
  return Result.failure(saveResult.error);
}
return Result.success(session);
```

Update the test at `focus_practice_service_test.dart:506-516` to use a fake whose `save` returns `Result.failure` (matching the real contract) and assert `startPracticeSession` propagates `Result.failure`.
