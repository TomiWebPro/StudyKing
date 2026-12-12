# SessionHistoryScreen._dismissStaleSession discards save Result — dismissal silently fails
Status: claimed by opencode-agent at 2026-10-12T03:03:49Z

## Severity
Low-medium — the user confirms dismissing a stale session, but a failed Hive write is silently dropped; `_loadSessions()` then reloads the still-incomplete session from Hive and the stale-session banner reappears, with no error shown.

## Affected area
Sessions — `lib/features/sessions/presentation/session_history_screen.dart` (`_dismissStaleSession`, lines 507-531; save at line 528; caller at line 623).

## Description
When a session looks stale (no end time, not completed, older than the recent window — `_isStale` at lines 501-505), the row shows a stale-session banner whose button calls `_dismissStaleSession`. That method marks the session completed and persists it, **discarding the `Future<Result<void>>`** from `SessionRepository.save`, then reloads:

```dart
if (confirmed == true && mounted) {
  final dismissed = session.copyWith(completed: true);
  await _sessionRepository.save(dismissed.id, dismissed);  // line 528 — Result discarded
  _loadSessions();                                          // line 529 — reload from Hive
}
```

`Repository.save` → `Repository.put` catches every exception internally and returns `Result.failure` — it never throws (`lib/core/data/repository.dart:67-75`). So a failed write is silently dropped, and `_loadSessions()` reloads the session from Hive where it is still incomplete — the stale-session banner is still there after the user dismissed it, with no explanation and no error feedback.

The open `session-history-delete-failure-masked-as-success.md` issue covers the `_deleteSession` delete (line 276) and the Undo save (line 288) in the same file, but not this third call site (`_dismissStaleSession`, line 528).

## Steps to reproduce
1. Open Session History with a stale session (started long ago, never completed — shows the "stale session" banner).
2. Make the sessions Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
3. Tap the stale-session banner's dismiss button and confirm the dialog.
4. Observe: the list reloads and the stale-session banner is still shown; no error is displayed.

**Expected vs Actual**

- **Expected:** the save `Result` is checked; on failure the error is logged (`_logger.w`) and surfaced (SnackBar) and the lists are left untouched.
- **Actual:** save failures are silent; the dismissal has no lasting effect and no feedback is given.

## Code analysis
- `lib/features/sessions/presentation/session_history_screen.dart:528` — `await _sessionRepository.save(dismissed.id, dismissed);` result discarded.
- `lib/features/sessions/presentation/session_history_screen.dart:529` — `_loadSessions()` reloads from Hive, re-exposing the still-incomplete session.
- `lib/features/sessions/presentation/session_history_screen.dart:623` — stale-banner button `onPressed: () => _dismissStaleSession(session)`.
- `lib/features/sessions/presentation/session_history_screen.dart:501-505` — `_isStale` definition.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
```dart
if (confirmed == true && mounted) {
  final dismissed = session.copyWith(completed: true);
  final saveResult = await _sessionRepository.save(dismissed.id, dismissed);
  if (saveResult.isFailure) {
    _logger.w('Failed to dismiss stale session', saveResult.error);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
      );
    }
    return;
  }
  _loadSessions();
}
```
Add a widget test with a fake `SessionRepository` whose `save` returns `Result.failure`, asserting the session remains flagged stale and an error SnackBar appears.
