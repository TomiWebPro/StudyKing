# Practice session completes and shows results **without persisting** after a failed auto-save (stuck `_sessionAutoSaved` flag)

**Severity:** high
**Affected area:** Practice feature — `lib/features/practice/presentation/screens/practice_session_screen.dart`
**Reported by:** code audit (follow-up to commit 81f853a "practice session screen surfaces auto-save failures instead of finalizing")

## Description

Commit 81f853a made the practice session screen propagate `autoSaveSession`
failures (good), but it sets the `_sessionAutoSaved` guard flag **before**
attempting the save:

- `_completeSession()` — `lib/features/practice/presentation/screens/practice_session_screen.dart:429`
- `_finalizeSession()` — `lib/features/practice/presentation/screens/practice_session_screen.dart:571`

```dart
if (!_sessionAutoSaved) {
  _sessionAutoSaved = true;                      // set BEFORE the save…
  final saveResult = await _sessionService.autoSaveSession(...);
  if (saveResult.isFailure) {
    _logger.w('Failed to auto-save practice session', saveResult.error);
    if (mounted) { /* …snackbar… */ }
    return;                                      // …and never reset on failure
  }
}
```

When the save fails (Hive box not open, disk full, etc.) the early `return`
leaves `_sessionAutoSaved == true`. The user correctly stays on the session
with an error snackbar — but the *next* completion attempt finds
`!_sessionAutoSaved == false`, **skips the save entirely**, records plan
adherence, marks the session complete and shows "Practice Complete!" results.

The session is never written to `SessionRepository`, so it disappears from
history, stats and adherence — yet the UI reports success. This masks the
save failure as success on the second attempt, which is exactly the failure
mode the recent fix series (fc2e09b, bca5b2f, 81f853a) was written to
eliminate, and it defeats the code's own stated intent:

- `:443-444` — "Do not record adherence or show the mistake review for a session that was not persisted."
- `:585-586` — "Do not record adherence or mark the session complete when the session was not persisted."

## Steps to reproduce

**Exit path (simplest):**

1. Start a practice session; force the session repository save to fail
   (e.g. close the `sessions` Hive box, or make `SessionRepository.save`
   return `Result.failure`, as the `_FailingSaveSessionRepository` fake in
   `test/features/practice/presentation/screens/practice_session_screen_test.dart`
   already does).
2. Press the back button → confirm dialog → tap **Exit**.
   `_finalizeSession()` runs, `autoSaveSession` fails, snackbar shown,
   `_sessionAutoSaved` is now stuck `true`, session stays open. ✅ correct.
3. Press the back button again → tap **Exit** again.
   `_finalizeSession()` runs again: `_isSessionComplete` is still `false`,
   `!_sessionAutoSaved` is `false`, so the save is **skipped**;
   `_recordAdherence()` runs and `_isSessionComplete = true` (`:594-597`).
4. `build()` (`:719-727`) now renders `PracticeResultsScreen` inline —
   "Practice Complete!" with question/correct stats.

**Finish path:** on the last question, tap **Next** → `_nextQuestion()`
(`:412`) → `_completeSession()` fails to save and returns early; tap **Next**
again → `_completeSession()` skips the save, records adherence, shows the
mistake review and pops with `PracticeSessionResult` (`:448-458`) — again
without the session ever being persisted.

## Expected vs Actual

- **Expected:** every completion attempt that ends in "Practice Complete!" /
  results must correspond to a persisted session. A failed save should be
  retried on the next completion attempt (or the session must stay
  permanently un-finalized), so adherence is never recorded and results are
  never shown for an unpersisted session.
- **Actual:** the second completion/exit attempt silently finalizes the
  session **without saving it** — the row is missing from session history,
  overall stats and plan adherence, while the user sees the success screen
  and plan adherence is recorded against a session that doesn't exist.

## Code analysis

- `lib/features/practice/presentation/screens/practice_session_screen.dart:429` —
  `_sessionAutoSaved = true;` in `_completeSession()` is assigned before
  `autoSaveSession` is awaited and is not reset when the save fails
  (early `return` at `:445`).
- `lib/features/practice/presentation/screens/practice_session_screen.dart:571` —
  same pattern in `_finalizeSession()` (early `return` at `:591`).
- `:412` — `_nextQuestion()` re-enters `_completeSession()` on the last
  question, so the finish path is reachable a second time.
- `:600-627` — `_onWillPop()` re-enters `_finalizeSession()` (`:617`) every
  time the user confirms Exit, so the exit path is reachable a second time.
- `:594-597` — after the (skipped) save, `_recordAdherence()` runs and
  `_isSessionComplete = true` is set; `:719-727` then renders
  `PracticeResultsScreen` inline, i.e. the success UI for an unsaved session.
- `_restartSession()` (`:640`) and `_startMistakeRedo()` (`:504`) do reset
  `_sessionAutoSaved = false`, confirming the flag is meant to be retryable
  per attempt — the failed-save path is the one place it isn't reset.
- The new widget tests added in 81f853a
  (`test/features/practice/presentation/screens/practice_session_screen_test.dart`,
  group "auto-save failure handling") only assert the **first** attempt stays
  on the session; no test covers the second completion attempt, which is why
  the regression went unnoticed.

## Suggested approach

1. Move the flag assignment into the success path (or reset it on failure):

   ```dart
   if (!_sessionAutoSaved) {
     final saveResult = await _sessionService.autoSaveSession(...);
     if (saveResult.isFailure) {
       _logger.w(...); /* snackbar */
       return;                    // _sessionAutoSaved stays false → retry next attempt
     }
     _sessionAutoSaved = true;    // only mark saved once persisted
   }
   ```

   This makes the second Exit/Next attempt retry the save; if it fails again
   the snackbar is shown again and the session still isn't finalized.
2. Alternatively, keep a separate `_sessionSaveFailed` terminal state that
   blocks completion until the user restarts the session — but retrying the
   save is the friendlier behavior.
3. Add a regression widget test: with a failing `SessionRepository.save`,
   confirm Exit twice (or Next twice on the last question) and assert that
   "Practice Complete!" is **not** shown and `SessionRepository.save` was
   attempted more than once (i.e. the failure is not masked as success).
