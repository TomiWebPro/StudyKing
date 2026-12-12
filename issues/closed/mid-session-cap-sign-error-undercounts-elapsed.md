# Mid-session daily-cap check subtracts (instead of adds) the current session's elapsed time — warning never fires while a session is in progress

**Severity:** major
**Affected area:** Sessions / Focus mode overwork guard — `lib/features/sessions/services/study_timer_service.dart` (`isDailyCapExceededMidSession`); consumer: `lib/features/focus_mode/presentation/focus_timer_screen.dart` (`_checkMidSessionCap`)
**Reported by:** codebase audit

## Description

`StudyTimerService.isDailyCapExceededMidSession()` is the guard that, once a minute during a focus session, decides whether to show the "daily limit reached" dialog (which offers to end the session). It computes:

```dart
final totalMs = (todayStatsResult.data!['totalMs'] as int? ?? 0);
final withoutCurrent = _elapsedMs > 0 ? totalMs - _elapsedMs : totalMs;
return Result.success((withoutCurrent ~/ msPerMinute) >= capMinutes);
```

`totalMs` comes from `SessionRepository.getTodayStats()`, which sums `actualDurationMs` over today's **persisted** sessions. The current in-progress session is persisted **once** at `startSession` (`study_timer_service.dart:148`) with `actualDurationMs` defaulting to `0` (`session_model.dart:125`), and is only re-saved with the real duration at `completeSession` (`:221`) / `cancelSession` (`:248`). There is no live re-save during the session (verified: the only `.save(` calls for the current session are at start/complete/cancel).

Therefore `totalMs` **already excludes** the current session's elapsed time. Subtracting `_elapsedMs` a second time (`:97`) double-removes it, so the computed total is too low by the current session's elapsed minutes. The sign is wrong: it should **add** the current session's elapsed time, exactly as the sibling `isDailyCapReached(additionalMinutes)` does (`study_timer_service.dart:81`: `todayMinutes + additionalMinutes`).

## Steps to reproduce

1. Set a daily cap (e.g. 120 min) and study 100 min in earlier sessions today.
2. Start a 60-min focus session.
3. Keep the session open past the point where cumulative time crosses the cap (at 20 min into the session, real cumulative = 120 min).
4. Observe whether the "daily limit reached" dialog appears.

**Expected vs Actual**

- **Expected:** the mid-session check computes `(totalMs + _elapsedMs) ~/ msPerMinute >= capMinutes`, so the "daily limit reached" dialog (with "end session") appears as soon as cumulative time — including the running session — reaches the cap.
- **Actual:** it computes `(totalMs - _elapsedMs)`, which is always `<= totalMs`. Since the running session contributes 0 to `totalMs`, the check never reaches the cap during a session that is what pushes the student over. The dialog is suppressed for the entire session (it only fires in the narrow case where *prior* sessions already exceeded the cap and the current session is still short).

## Code analysis

- `lib/features/sessions/services/study_timer_service.dart:96-98` — `totalMs - _elapsedMs` subtracts the current session's elapsed time that was never present in `totalMs`.
- `lib/features/sessions/services/study_timer_service.dart:134-148` — `startSession` persists the session with `actualDurationMs` unset (defaults to `0`); `_elapsedMs` is reset to `0` and grows via the periodic timer.
- `lib/features/sessions/services/study_timer_service.dart:221,248` — the session is re-saved with the real `actualDurationMs` only at completion/cancellation.
- `lib/features/sessions/services/study_timer_service.dart:81` — `isDailyCapReached` uses the correct `todayMinutes + additionalMinutes` pattern.
- `lib/features/focus_mode/presentation/focus_timer_screen.dart:251-283,285-294` — `_checkMidSessionCap` calls this every minute (`_onTick`) and on `resumed`; when it returns `true` it shows the `dailyLimitReached` dialog with an "end session" action (`:256-279`).

## Suggested approach

Change the mid-session total to include the running session's elapsed time:

```dart
final withCurrent = totalMs + _elapsedMs;
return Result.success((withCurrent ~/ msPerMinute) >= capMinutes);
```

Add a unit test with a fake `SessionRepository` seeded with prior-session minutes and a `StudyTimerService` mid-session with a known `_elapsedMs`, asserting `isDailyCapExceededMidSession()` returns `true` exactly when `priorMinutes + elapsedMinutes >= capMinutes` (and `false` otherwise).
