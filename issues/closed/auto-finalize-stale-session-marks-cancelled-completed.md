# `_autoFinalizeStaleSessions` marks cancelled sessions as `completed: true`, inflating completed-session counts and study streaks

**Severity:** minor
**Affected area:** Core engagement / sessions — `lib/core/services/engagement_scheduler.dart` (`_autoFinalizeStaleSessions`); consumers: `SessionRepository.getTodayCompletedSessionCount` / `getTodayStats`, `DashboardService.getFocusStats`, `SessionRepository.getConsecutiveStudyDays`
**Reported by:** codebase audit

## Description

On startup, `EngagementScheduler._autoFinalizeStaleSessions()` sweeps sessions that were left open >24 h ago and finalizes them. It sets the status to `cancelled` but simultaneously sets `completed: true`:

```dart
final finalized = session.copyWith(
  status: SessionStatus.cancelled,
  endTime: session.startTime.add(
    Duration(minutes: session.plannedDurationMinutes ?? 30),
  ),
  completed: true,
);
```

`status: cancelled` and `completed: true` are contradictory. The canonical "session was abandoned / cancelled" path, `StudyTimerService.cancelSession()` (`study_timer_service.dart:235-256`), correctly sets `completed: false` together with `endTime`. `Session.isActive` is `!completed && endTime == null`, and every "completed sessions" counter keys off the `completed` flag.

## Steps to reproduce

1. Start a focus/tutoring session, then kill the app (or leave it open) without completing it, so the session has `endTime == null`, `completed == false`, `startTime` >24 h ago.
2. Restart the app (runs `EngagementScheduler.init()` → `_autoFinalizeStaleSessions()`).
3. Check today's/yesterday's "completed sessions" count and the study-day streak.

**Expected vs Actual**

- **Expected:** the stale session is finalized as `SessionStatus.cancelled` with `completed: false` (matching `cancelSession`), so it is not counted as a completed session and does not create a study day.
- **Actual:** the session is saved with `completed: true`, so:
  - `SessionRepository.getTodayCompletedSessionCount()` (`:156-160`, `where((s) => s.completed)`) counts it as completed.
  - `SessionRepository.getTodayStats()['completedSessions']` (`:179`) is inflated.
  - `DashboardService.getFocusStats()` (`dashboard_service.dart:111`, `focusToday.where((s) => s.completed).length`) reports a bogus "completed sessions" value.
  - `SessionRepository.getConsecutiveStudyDays()` (`:233-237`, `s.completed || s.actualDurationMs > 0`) counts the abandoned session as a study day, inflating the streak (the abandoned session has `actualDurationMs == 0`, so only the wrong `completed: true` makes it qualify).

## Code analysis

- `lib/core/services/engagement_scheduler.dart:397-403` — `copyWith(status: SessionStatus.cancelled, ..., completed: true)` is internally inconsistent.
- `lib/features/sessions/services/study_timer_service.dart:235-256` — `cancelSession()` sets `completed: false` for a cancelled session (the correct reference behavior).
- `lib/core/data/models/session_model.dart:140` — `isActive => !completed && endTime == null`.
- `lib/core/data/repositories/session_repository.dart:156-160,179,233-237` — completed-session and streak counters key off `completed`.
- `lib/features/dashboard/services/dashboard_service.dart:111` — dashboard "completed sessions" uses `s.completed`.

## Suggested approach

Set `completed: false` (matching `cancelSession`) when finalizing a stale session as cancelled:

```dart
final finalized = session.copyWith(
  status: SessionStatus.cancelled,
  endTime: session.startTime.add(
    Duration(minutes: session.plannedDurationMinutes ?? 30),
  ),
  completed: false,
);
```

Add a unit test: seed a stale orphaned session (`endTime == null`, `completed == false`, `startTime` 25 h ago), run `_autoFinalizeStaleSessions`, and assert the saved session has `status == SessionStatus.cancelled` **and** `completed == false`, and that `getConsecutiveStudyDays()` does not gain a day from it.
