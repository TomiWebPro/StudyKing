# Unlogged catch blocks in widget layer — SnackBar/error-state UI shown, exception never logged

**Severity:** minor
**Affected area:** Presentation — focus timer, ingestion upload screen, practice/exam screens, session tracker, settings, tutor, mentor
**Reported by:** codebase audit

## Description

AGENTS.md error-handling conventions state: "Every catch must log the error with a descriptive message." The following widget `catch` blocks show a SnackBar or set an error-state string but never log the caught exception. The stack trace is discarded, so failures that users report via the UI (e.g., "I got 'No weak areas found' even though I have weak areas") cannot be diagnosed from logs. Several catches also conflate real errors with legitimate empty states, showing misleading messages.

Prior closed issues (`silent-catch-blocks-missing-logger.md`, `focus-timer-screen-empty-catch-block.md`) covered other files/lines (subject tabs, `planner_providers`, `practice_screen:720`, `focus_timer_screen:242`). The locations below are disjoint and unfixed. Every file listed already declares a `static final Logger _logger`, so the fix is a one-line addition per catch.

## Steps to reproduce

Not applicable — visible via source inspection. Behavioral example: in ExamSessionScreen, make `questionRepo.getBySubject` throw (e.g., unopen box); the user sees the "no questions available" dialog and logs record nothing.

## Expected vs Actual

- **Expected:** each catch logs the exception (`_logger.w('...', e)`) in addition to the user-facing SnackBar/state.
- **Actual:** the exception is swallowed; only UI feedback is given. In `exam_session_screen.dart` and `practice_screen.dart` the UI feedback is an empty-state message ("no weak areas", "no questions"), which is factually wrong when the cause is an exception.

## Code analysis

- `lib/features/focus_mode/presentation/focus_timer_screen.dart:392-398` (`_startFocus`), `:463-469` (`_startWeakAreasPractice`), `:495-501` (`_startSpacedRepetition`) — catch shows a SnackBar (`errorStartingSession`, `noWeakAreasFound`, `noQuestionsAvailable`) without logging; `_logger` declared at line 45.
- `lib/features/ingestion/presentation/upload_screen.dart:114-120` (file-picker failure), `:146-154` (camera capture failure), `:187-195` (URL fetch failure), `:417-425` (upload failure) — catch shows error SnackBar or sets `_error` state without logging; `_logger` declared at line 41.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:138-145` (`_loadQuestions`) — catch sets `_totalAvailableQuestions = 0` and shows the "no questions" dialog for **any** exception, conflating error with empty state; no logging despite `_logger` at line 42.
- `lib/features/practice/presentation/screens/practice_screen.dart:428-432, 468-474, 536-541, 705-711, 771-777, 819-825, 850-856` — seven catch blocks that show empty-state SnackBars (`noWeakAreasFound`, `noSourcesAvailable`, `noTopicsAvailable`, `noQuestionsAvailable`) for genuine exceptions without logging; `_logger` declared at line 56.
- `lib/features/sessions/presentation/session_tracker_screen.dart:212-218` (`_saveManualSession`) — catch shows `failedToSaveSession` SnackBar without logging; `_logger` declared at line 38.
- `lib/features/settings/presentation/settings_screen.dart:139-141` (`build` catch) — delegates to `_buildSettingsError` (line 417) which renders a generic error UI and never logs the exception; `:847-849` (`_getSrValue`) — catch returns the default value silently on any Hive read failure; `:1915-1923` (model-list load catch) — sets `_error` state without logging; `_logger` declared at line 79.
- `lib/features/teaching/presentation/tutor_screen.dart:163-170` (initialization catch) — sets `_initError`/`_initErrorMessage` state without logging; `_logger` declared at line 58.
- `lib/features/mentor/presentation/mentor_screen.dart:1412-1416` (subject-resolution catch inside a builder callback) — shows `unableToResolveSubject` SnackBar without logging; the class's `_logger` is used elsewhere (e.g., line 167).

## Suggested approach

1. Add `_logger.w('<descriptive context>', e)` (or `.e()` for unexpected exceptions) to each listed catch, keeping the existing user-facing UI.
2. For `exam_session_screen.dart:_loadQuestions` and the `practice_screen.dart` launch-path catches, consider distinguishing error from empty state (e.g., show a generic error SnackBar/dialog on exception and reserve the empty-state message for the verified-empty case).
3. Verify with `flutter analyze` (must stay clean) and existing widget tests.
