# PracticeSessionScreen discards autoSaveSession's Result — failed saves still finalize as success

## Severity
Medium — a completed practice session is silently lost (no history row, no stats, no error feedback) whenever the Hive write fails; the user sees the results screen and adherence is recorded as if the session had persisted.

## Affected area
Practice — `lib/features/practice/presentation/screens/practice_session_screen.dart` (`_completeSession` line 430, `_finalizeSession` line 557); service `lib/features/practice/services/practice_session_service.dart` (`autoSaveSession`, lines 64-95).

## Description
Commit `fc2e09b` ("fix: autoSaveSession no longer masks save failure as success") fixed the **service** to check the save `Result` and return `Result.failure` (see closed `issues/closed/practice-session-service-autosave-discards-save-failure.md`). That closed issue's "Expected" was: *"the save Result is checked; on failure autoSaveSession logs with `_logger.w` and returns `Result.failure(saveResult.error)` **so the caller can surface an error instead of finalizing**"* — but the caller side was never updated. Both live call sites still discard the `Result`:

```dart
// _completeSession, line 428-434
if (!_sessionAutoSaved) {
  _sessionAutoSaved = true;
  await _sessionService.autoSaveSession(          // line 430 — Result discarded
    questionsAnswered: _questions.length,
    correctAnswers: _correctAnswers,
  );
}
await _recordAdherence();                          // proceeds as if saved
```

```dart
// _finalizeSession, line 552-566
if (!_sessionAutoSaved) {
  _sessionAutoSaved = true;
  await _sessionService.autoSaveSession(          // line 557 — Result discarded
    questionsAnswered: _questions.length,
    correctAnswers: _correctAnswers,
  );
}
_recordAdherence();                                // also not awaited; proceeds regardless
```

`SessionRepository.save` → `Repository.put` catches every exception and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`). So when the sessions box is unavailable (not open / disk full / corrupted), `autoSaveSession` now correctly returns `Result.failure`, but the screen ignores it: it records adherence for a session that was never stored, shows the mistake review / results screen, and the completed session vanishes from history and all dashboard stats with no error shown to the user. The failure is only visible in the debug log (`practice_session_service.dart:87`).

## Steps to reproduce
1. Make the sessions Hive box unavailable/failing (box not open, disk full).
2. Complete a practice session (triggers `_completeSession` → `autoSaveSession` at `practice_session_screen.dart:430`), or exit early (WillPopScope → `_finalizeSession` at `:557`).
3. Observe: the results screen shows normally and adherence is recorded, but after reload the session is missing from Session History and today's/dashboard stats — with no error message.

**Expected vs Actual**

- **Expected:** the caller checks the `Result`; on failure it logs (`_logger.w`) and surfaces the error (SnackBar `somethingWentWrong`) instead of finalizing/navigating to results, or at minimum does not record adherence for a session that was not persisted.
- **Actual:** save failures are silently dropped at the call site; the session is lost and the user is told (by the results UI) that the practice completed normally.

## Code analysis
- `lib/features/practice/presentation/screens/practice_session_screen.dart:430` — `_completeSession` discards `autoSaveSession`'s `Future<Result<void>>`, then calls `_recordAdherence()` (line 435) and navigates to results (line 441-449).
- `lib/features/practice/presentation/screens/practice_session_screen.dart:557` — `_finalizeSession` discards the `Result`, then `_recordAdherence()` (line 562, also unawaited) and sets `_isSessionComplete` (line 564).
- `lib/features/practice/services/practice_session_service.dart:84-90` — service now returns `Result.failure(saveResult.error)` on save failure (fixed in `fc2e09b`), so the failure is detectable — just not handled.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.
- `issues/closed/practice-session-service-autosave-discards-save-failure.md` — covered the service-side masking only; the caller-side discard remains.

## Suggested approach
```dart
final saveResult = await _sessionService.autoSaveSession(
  questionsAnswered: _questions.length,
  correctAnswers: _correctAnswers,
);
if (saveResult.isFailure) {
  _logger.w('Failed to auto-save practice session', saveResult.error);
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
    );
  }
  return; // do not record adherence / finalize for a session that was not persisted
}
```
Apply at both call sites (and `await _recordAdherence()` at line 562). Add a widget test with a fake `PracticeSessionService` whose `autoSaveSession` returns `Result.failure`, asserting an error SnackBar appears and the results screen is not reached.
