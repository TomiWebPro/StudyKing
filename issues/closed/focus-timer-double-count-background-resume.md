# Focus timer double-counts elapsed time after backgrounding (reconcile does not reset `_lastTickTime`)
Status: claimed by opencode-agent at 2026-10-11T17:58:48Z

**Severity:** minor
**Affected area:** Sessions / Focus mode — `lib/features/sessions/services/study_timer_service.dart` (`reconcileElapsedMs`), `lib/features/focus_mode/presentation/focus_timer_screen.dart` (`_reconcileBackgroundTime`)
**Reported by:** codebase audit

## Description

`StudyTimerService._startTimer` runs a 1-second periodic timer that adds `now.difference(_lastTickTime)` to `_elapsedMs` and then updates `_lastTickTime`. When the app is backgrounded (timers are suspended on mobile), `_lastTickTime` freezes at the last tick before backgrounding.

On resume, the screen reconciles the gap:

```dart
void _reconcileBackgroundTime() {
  ...
  final expectedMs = DateTime.now().millisecondsSinceEpoch - _lastTickMs;
  if (expectedMs > 2000) {
    ...
    _service.reconcileElapsedMs(clampedMs);   // adds the whole background gap
    ...
  }
}
```

but `reconcileElapsedMs` only does `_elapsedMs += expectedMs` — it **never resets the service's `_lastTickTime`**. The next periodic tick (1 s after resume) therefore computes `diff = now - _lastTickTime`, which still spans the background gap, and adds it again (clamped to 5 s per tick). The background period is counted twice: once in full via `reconcileElapsedMs`, plus up to another 5 s via the stale tick.

## Steps to reproduce

1. Start a focus session (25 min).
2. Background the app for, say, 60 seconds, then return to it.
3. Watch the elapsed-time counter immediately after resume, and compare total elapsed after a minute against wall-clock time.

**Expected vs Actual**

- **Expected:** elapsed time increases by the true background duration exactly once.
- **Actual:** the background gap is added by `reconcileElapsedMs`, then the next tick re-adds up to 5 s of the same period (up to 5 s of inflated elapsed time per background/resume cycle).

## Code analysis

- `lib/features/sessions/services/study_timer_service.dart:52-61` — `reconcileElapsedMs` adds `expectedMs` to `_elapsedMs` without touching `_lastTickTime`.
- `lib/features/sessions/services/study_timer_service.dart:157-172` — `_startTimer`'s tick computes `diff = now.difference(_lastTickTime!)`; `_lastTickTime` is only refreshed per tick, so a stale value re-covers the reconciled gap.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:96-99` — `didChangeAppLifecycleState` calls `_reconcileBackgroundTime()` on `resumed`.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:107-118` — `_reconcileBackgroundTime` computes the gap from the screen-side `_lastTickMs` and calls `reconcileElapsedMs`.

## Suggested approach

Reset the tick clock when reconciling: in `reconcileElapsedMs`, after `_elapsedMs += expectedMs`, set `_lastTickTime = DateTime.now()` so the next tick measures only post-resume time. Add a unit test with a fake clock: tick, simulate a background gap, call `reconcileElapsedMs(gap)`, tick once more, and assert `elapsedMs` equals the true elapsed (not gap + stale tick).
