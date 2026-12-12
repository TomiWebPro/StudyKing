# Mentor reschedule discards `PendingActionRepository.create()`'s `Result` — "reschedule pending" message shown even when the action was never recorded
Status: claimed by mentor-schedule-fixer at 2026-10-12T01:43:46Z

## Severity
Medium — the student is told a reschedule request is pending for mentor confirmation, but a failed Hive write means no `PendingActionModel` exists; the reschedule silently never happens.

## Affected area
Mentor — `lib/features/mentor/services/mentor_schedule_handler.dart` (`_suggestRescheduleInner`, lines 181-233; discard at line 227; unconditional success at line 233).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. `_suggestRescheduleInner` (wrapped by the public `suggestReschedule` at line 169 via `Result.capture`) builds a `PendingActionModel` for the proposed reschedule, then awaits `_pendingActionRepo.create(action)` at line 227 **discarding the `Future<Result<void>>`**, and returns `Result.success(msg)` where `msg` is the localized `mentorReschedulePending` string:

```dart
await _pendingActionRepo.init();
await _pendingActionRepo.create(action);          // line 227 — Future<Result<void>> dropped

final msg = lookupAppLocalizations(Locale(_localeName)).mentorReschedulePending(
  session.topicTitle,
  localizedDateTime(nextFree, _localeName),
);
await _memory.addSystemMessage(msg);
return Result.success(msg);                        // line 233 — unconditional
```

`PendingActionRepository.create` (`lib/features/planner/data/repositories/pending_action_repository.dart:15-17`) returns `Future<Result<void>>` and `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure` — it never throws. So when the pending-actions box is unwritable, `create` returns `Result.failure`, the `await` completes normally, and the handler reports a pending reschedule that was never persisted. The mentor's pending-action list (`getPending`) will not contain the request, so the reschedule is lost.

## Steps to reproduce
1. Make the pending-actions Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. Ask the mentor to reschedule a lesson (`suggestReschedule`).
3. Observe: the mentor replies "reschedule pending …" (`mentorReschedulePending`), but `PendingActionRepository.getPending` has no new record and the lesson is never rescheduled.

**Expected vs Actual**

- **Expected:** the `create` `Result` is checked; on failure the error is logged and `Result.failure` is returned so the mentor reports that the request could not be recorded.
- **Actual:** write failures are silent; the student is told the reschedule is pending when nothing was saved.

## Code analysis
- `lib/features/mentor/services/mentor_schedule_handler.dart:227` — `await _pendingActionRepo.create(action);` result discarded.
- `lib/features/mentor/services/mentor_schedule_handler.dart:229-233` — success message built and returned unconditionally.
- `lib/features/mentor/services/mentor_schedule_handler.dart:169-175` — public `suggestReschedule` wraps `_suggestRescheduleInner` with `Result.capture`, so a `Result.failure` from the inner method would propagate correctly if it were returned.
- `lib/features/planner/data/repositories/pending_action_repository.dart:15-17` — `create` returns `Future<Result<void>>`.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
```dart
final createResult = await _pendingActionRepo.create(action);
if (createResult.isFailure) {
  _logger.w('Failed to record reschedule pending action', createResult.error);
  return Result.failure(createResult.error);
}
```
