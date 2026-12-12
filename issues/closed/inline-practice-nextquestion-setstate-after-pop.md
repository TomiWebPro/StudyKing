# Inline practice widget: `_nextQuestion` calls `setState` after the `recordAttempt` await with no `mounted` guard

**Severity:** minor
**Affected area:** Focus mode — `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart` (`_nextQuestion`, `_finish`)
**Reported by:** codebase audit

## Description

`_nextQuestion` awaits `MasteryRecorder.recordAttempt` (a Hive write) and then mutates state through **unguarded** `setState` calls:

```dart
await _masteryRecorder.recordAttempt(...);   // lines 163-172 — async gap (Hive write)
...
if (_currentIndex + 1 >= _questions.length) {
  _finish();        // line 178 → setState(() => _isComplete = true) at 190-192
  return;
}
setState(() {       // lines 182-187 — no mounted check
  _currentIndex++;
  ...
});
```

The inline practice view is rendered by `FocusTimerScreen` only when **no focus session is active** (`focus_timer_screen.dart` build: `else if (_inlinePracticeActive && _inlinePracticeSubject != null)`), and the screen's `PopScope` is `canPop: !_service.hasActiveSession` (`focus_timer_screen.dart:559-560`) — so during inline practice the back button/gesture is **free**. If the user pops the screen while `recordAttempt` is in flight, the `State` is disposed and the `setState` at line 182 (or `_finish`'s `setState` at line 191) runs on the dead `State` → `setState() called after dispose()` FlutterError.

The `recordAttempt` call itself is wrapped in `try/catch` (lines 162-175), but that only logs recorder failures — it does nothing about the disposal race, and the `setState`s after it are unguarded. `_nextQuestion` is reachable from the UI (`onPressed: _nextQuestion` at `inline_practice_widget.dart:303`, after the user taps Submit at line 312).

## Steps to reproduce

1. Open Focus Mode with no active session; start inline practice (pick a subject/topic).
2. Answer a question (Submit), then tap "Next" and immediately press back while `recordAttempt` (Hive write) is in flight.
3. The write completes after the pop → `setState` at line 182 (or 191) on the disposed `State` → FlutterError.

**Expected vs Actual**

- **Expected:** `if (!mounted) return;` after the `await _masteryRecorder.recordAttempt(...)` (line 172), before `_finish()`/`setState`.
- **Actual:** unguarded `setState` at `inline_practice_widget.dart:182-187` and `191` after the async gap.

## Code analysis

- `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart:163-172` — `await _masteryRecorder.recordAttempt(...)` (async gap).
- `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart:178-180` — `_finish()` call after the gap → `setState(() => _isComplete = true)` at `inline_practice_widget.dart:190-192`, unguarded.
- `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart:182-187` — unguarded `setState` advancing `_currentIndex`.
- `lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart:303` — `onPressed: _nextQuestion` (UI-reachable).
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:559-560` — `PopScope(canPop: !_service.hasActiveSession)`; inline practice only renders when `!hasActiveSession`, so the route pops freely during the await.

## Suggested approach

Add `if (!mounted) return;` immediately after the `recordAttempt` await (line 172), before the `_finish()` branch and the `setState` at line 182.
