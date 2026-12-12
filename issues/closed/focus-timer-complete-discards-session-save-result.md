# `FocusTimerScreen._onInlinePracticeComplete` discards `FocusSessionRepository.save()`'s `Result` — completed focus session silently lost on write failure
Status: claimed by issue-fixer at 2026-10-11T22:37:02Z

## Severity
Medium — an inline-practice completion is reported to the user (session-completed UI state) even when the `FocusSession` was never persisted; the `catch` is dead code for Hive failures because the repository catches internally.

## Affected area
Focus mode — `lib/features/focus_mode/presentation/focus_timer_screen.dart` (`_onInlinePracticeComplete`, starts line 1036; discard at line 1094).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. `_onInlinePracticeComplete` builds the `FocusSession` summary and persists it:

```dart
try {
  final repo = await ref.read(focusSessionRepositoryProvider.future);
  await repo.save(focusSession);          // line 1094 — Future<Result<void>> dropped
} catch (e) {
  _logger.w('Failed to persist focus session', e);
}
```

`FocusSessionRepository.save` (`lib/features/focus_mode/data/repositories/focus_session_repository.dart:25-34`) catches every exception internally and returns `Result.failure` — it never throws. Therefore the `catch` at line 1095-1097 is unreachable for Hive-level failures (box not open, disk full, corrupted box): `save` returns `Result.failure`, the `await` completes normally, and the method proceeds to `setState` (line 1100+) marking the session completed in the UI. The completed focus session — including its accuracy, topic breakdown, and mastery changes — is silently lost.

This is a distinct call site from the open `focus-practice-service-start-session-discards-save-failure.md` issue (which covers `FocusPracticeService` line 162) and the closed `focus-timer-screen-empty-catch-block.md` issue (which covered the empty catch in `_recordAdherence` at line 242).

## Steps to reproduce
1. Make the focus-sessions Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. Complete an inline practice session from the focus timer (`_onInlinePracticeComplete`).
3. Observe: the completion UI updates normally, but `FocusSessionRepository.getAll` has no new record — the session (with its mastery changes and topic breakdown) is gone after reload, with no error shown.

**Expected vs Actual**

- **Expected:** the `save` `Result` is checked; on failure the error is logged (`_logger.w`, which the existing catch already does) **and** surfaced to the user (SnackBar), and the completion state reflects the persistence failure.
- **Actual:** save failures are silent; the session is shown as completed in the UI but never stored.

## Code analysis
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1094` — `await repo.save(focusSession);` result discarded.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1095-1097` — `catch` only fires for thrown exceptions; `FocusSessionRepository.save` returns `Result.failure` instead of throwing.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1100` — `if (mounted) { setState(...) }` proceeds to completion UI regardless.
- `lib/features/focus_mode/data/repositories/focus_session_repository.dart:25-34` — `save` catches internally and returns `Result.failure`.

## Suggested approach
```dart
final saveResult = await repo.save(focusSession);
if (saveResult.isFailure) {
  _logger.w('Failed to persist focus session', saveResult.error);
  if (mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.failedToSaveSession(l10n.somethingWentWrong))),
    );
  }
}
```
(or the closest existing localized failure string).
