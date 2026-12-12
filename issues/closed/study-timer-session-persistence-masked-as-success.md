# StudyTimerService masks session persistence failures as success

## Severity
High — start/complete/cancel of a focus session can fail to persist while the service returns success, fires the completion notification, and runs all completion callbacks; the session then vanishes from history and stats.

## Affected area
Sessions — `lib/features/sessions/services/study_timer_service.dart` (`startSession`, `completeSession`, `cancelSession`).

## Description
All three mutating methods call `await _repository.save(...)` and discard the returned `Future<Result<void>>`, then unconditionally return `Result.success(...)`:

```dart
await _repository.save(_currentSession!.id, _currentSession!);   // Result discarded
...
return Result.success(_currentSession!);
```

`Repository.save` → `Repository.put` catches all exceptions (including `StateError: Box "sessions" is not open`) and returns `Result.failure` — it never throws — so the surrounding `try/catch` only sees `startSession`'s pre-save logic. When the save fails:

- `startSession` (line 154): returns a `Session` the caller believes was persisted; the timer runs but nothing is stored.
- `completeSession` (line 227): the completion notification ("Focus Session Complete") is shown and all `_onSessionComplete` callbacks fire, yet the completed session is never written to the sessions box — history, dashboard stats, and adherence all miss it.
- `cancelSession` (line 254): same masking for cancelled sessions.

This is the same bug class fixed in `FlashcardGenerator` (commit 20fc443) and in the other services listed in the (closed) "services mask failed Result as success" issue — but `startSession`/`completeSession`/`cancelSession` were not part of that fix and still mask failures.

## Steps to reproduce
1. Ensure the sessions Hive box is not open (e.g. `HiveInitializer` failed) or make the Hive write fail.
2. Start a focus session, let it complete (or cancel it).
3. Observe: the completion notification fires and the UI reports success.
4. Open session history / dashboard stats: the session is missing.

**Expected vs Actual**

- **Expected:** each method checks the save `Result` and returns `Result.failure(error)` (logged with `_logger.w`) when persistence fails, so the UI can surface the error and not count the session.
- **Actual:** save failures are silently converted to `Result.success`, with notifications/callbacks fired as if the session was persisted.

## Code analysis
- `lib/features/sessions/services/study_timer_service.dart:154` — `startSession`: `await _repository.save(...)` result discarded, then `return Result.success(_currentSession!)` at line 156.
- `lib/features/sessions/services/study_timer_service.dart:227` — `completeSession`: save result discarded; notification (217-225) and `_onSessionComplete` callbacks (233-235) fire; `return Result.success(completed)` at 238.
- `lib/features/sessions/services/study_timer_service.dart:254` — `cancelSession`: save result discarded; `return Result.success(cancelled)` at 261.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` on error and never throws, so the `catch` at `study_timer_service.dart:157-160` cannot catch save failures.
- `lib/features/sessions/services/study_timer_service.dart:264-269` — `getTodayDurationMs` (fixed previously) shows the correct pattern: check `result.isFailure` and propagate.

## Suggested approach
Capture and propagate the save result in all three methods, e.g.:
```dart
final saveResult = await _repository.save(_currentSession!.id, _currentSession!);
if (saveResult.isFailure) {
  _logger.w('Failed to persist session', saveResult.error);
  return Result.failure(saveResult.error!);
}
```
For `completeSession`, only fire the notification and `_onSessionComplete` callbacks after a successful save. Add unit tests with a fake repository whose `save` returns `Result.failure`, asserting the methods return `Result.failure` and that completion callbacks do not fire.
