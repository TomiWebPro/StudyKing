# setState after await without mounted check in session/booking screens
Status: claimed by ling-3.1-flash at 2026-10-12T07:08:18Z

## Severity
Medium-low — `setState` is called after an `await` (modal picker/dialog, async Hive save) with no `mounted` guard; if the `State` is disposed while the async operation is in flight, it throws `setState() called after dispose()`.

## Affected area
Sessions / Focus / Planner — `lib/features/sessions/presentation/session_history_screen.dart`, `lib/features/focus_mode/presentation/focus_timer_screen.dart`, `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart`.

## Description
Several `setState` calls run after an `await` without checking `mounted`, in files not covered by the (now closed) exam/practice-screen issue:

1. `session_history_screen.dart:667-672` (`_showDatePicker`): `await showDatePicker(...)` → `if (picked != null) setState(...)` — unguarded.
2. `session_history_screen.dart:719-722` (`_showSubjectFilter`): `if (!mounted) return;` exists **before** `await showDialog(...)` (line 689) but nothing guards the `setState` **after** the dialog returns.
3. `focus_timer_screen.dart:537-540` (`_onWillPop`): `await _service.cancelSession()` (async Hive save) → `setState(() {})` — unguarded.
4. `focus_timer_screen.dart:1189-1192` (`FocusTimerWidget.onCancel`): `await _service.cancelSession(); setState(() {}); _loadStats();` — unguarded.
5. `lesson_booking_sheet.dart:332-334` (`_schedule`): after `await showDialog<bool>(...)`, the `confirmed != true` branch calls `setState(() => _isScheduling = false)` with no `mounted` check — the surrounding `finally` (lines 342-345) *does* guard with `mounted`, so the bare call at 333 both violates the convention and defeats the guard by throwing first.

The screen can be disposed while the modal route is open (programmatic navigation, a parent route pop, a tab switch, or a deep-link/notification navigation), making these reachable crash paths in debug and release.

## Steps to reproduce
1. Open Session History, tap the date-filter button to open the date picker (or the subject filter).
2. While the picker/dialog is open, have the screen disposed (e.g. programmatic navigation from another part of the app).
3. Pick a date / dismiss the dialog → `setState` runs on a disposed State → `FlutterError: setState() called after dispose()`.

Same pattern for the focus timer: tap the end-session button and have the screen disposed during the async `cancelSession()` Hive write; and for the lesson booking sheet: have the sheet disposed while the reschedule confirmation dialog is open, then dismiss it with "Cancel".

**Expected vs Actual**

- **Expected:** every post-`await` `setState` is guarded by `if (!mounted) return;` — as the codebase already does in the same files (e.g. `session_history_screen.dart:689`, `lesson_booking_sheet.dart:339-345`) and elsewhere (`mentor_screen.dart`).
- **Actual:** five call sites call `setState` on a possibly-disposed `State`.

## Code analysis
- `lib/features/sessions/presentation/session_history_screen.dart:659-672` — `_showDatePicker`: `await showDatePicker` → unguarded `setState` at 668.
- `lib/features/sessions/presentation/session_history_screen.dart:689-722` — `_showSubjectFilter`: `mounted` checked before the dialog (689) but `setState` at 719 is unguarded after it.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:537-540` — `_onWillPop`: `await _service.cancelSession(); setState(() {});`.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:1189-1192` — `onCancel`: `await _service.cancelSession(); setState(() {}); _loadStats();`.
- `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart:312-346` — `_schedule`: unguarded `setState` at 333 after `await showDialog`; the `finally` at 342-345 is correctly guarded, showing the intended pattern.

## Suggested approach
Add `if (!mounted) return;` (or wrap the `setState` in `if (mounted)`) immediately after each `await` and before the `setState` at the five call sites. In `lesson_booking_sheet.dart`, remove the redundant bare `setState` at line 333 (the `finally` already resets `_isScheduling` with a `mounted` guard). Add widget tests that dispose the `State` while the picker/dialog/save is in flight and assert no `setState() called after dispose()` error.
