# Practice/Exam session screens call setState after unguarded await in `_submitAnswer`

Status: claimed by opencode-issuefixer at 2026-10-12T19:15:28Z
**Severity:** minor
**Affected area:** Practice — `lib/features/practice/presentation/screens/practice_session_screen.dart` (`_submitAnswer`), `lib/features/practice/presentation/screens/exam_session_screen.dart` (`_submitAnswer`)
**Reported by:** codebase audit

## Description

Closed `session-screens-setstate-dialog-after-await-no-mounted-check`
fixed the **loading** paths (`_loadQuestions`), but both screens'
**submit** paths still call `setState` after an unguarded `await`:

- `practice_session_screen.dart:341-355` — `_submitAnswer`:
  `await _masteryRecorder.recordAttempt(...)` →
  `setState(() { _isSubmitted = true; _isFeedbackVisible = true; })`
  with no `mounted` check.
- `exam_session_screen.dart:251-265` — `_submitAnswer`: identical
  shape (`setState` at 262).

`MasteryRecorder.recordAttempt` performs four-plus sequential repository
writes (attempt create, mastery-graph update, question save,
question-mastery update), so the post-await window is real disk I/O.
The screens' `PopScope(canPop: false)` blocks casual back-presses, but
programmatic navigation (parent route pop, notification/deep-link
routing, tab switch) can dispose the `State` mid-write →
`setState() called after dispose()` FlutterError.

## Steps to reproduce

1. Open a practice or exam session and answer a question (submit).
2. While `recordAttempt`'s repository writes are in flight, have the
   screen disposed programmatically (parent pop, routed navigation).
3. The writes complete → `setState` runs on the disposed `State` →
   FlutterError.

## Expected vs Actual

- **Expected:** `if (!mounted) return;` between the
  `await _masteryRecorder.recordAttempt(...)` and the `setState` — the
  pattern the codebase already uses elsewhere.
- **Actual:** unguarded `setState` after a multi-write await in both
  screens.

## Code analysis

- `lib/features/practice/presentation/screens/practice_session_screen.dart:341-355`
  — `await _masteryRecorder.recordAttempt(...)` (341) → `setState`
  (355), no guard.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:251-265`
  — `await _masteryRecorder.recordAttempt(...)` (251) → `setState`
  (262), no guard.
- `lib/features/practice/services/mastery_recorder.dart:163-271` —
  `_persistAttempt`: four sequential awaited repository writes (206,
  215, 231, 243-256).

## Suggested approach

Add `if (!mounted) return;` immediately after each
`await _masteryRecorder.recordAttempt(...)` call, before
`_difficultyAdapter.recordResult(...)` / `setState(...)`. Widget tests
that dispose the screen while the mastery write is parked on a fake,
then complete it, would catch the regression.
