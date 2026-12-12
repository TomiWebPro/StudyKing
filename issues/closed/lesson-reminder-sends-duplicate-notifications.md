# Lesson-reminder check re-notifies every 5 minutes — up to 6 duplicate notifications per lesson
Status: claimed by ling-fix-1 at 2026-10-11T21:14:29Z

**Severity:** minor
**Affected area:** Engagement scheduler — `lib/core/services/engagement_scheduler.dart` (`_checkUpcomingLessons`, `_startLessonCheckTimer`)
**Reported by:** codebase audit (issue-finder)

## Description

`EngagementScheduler._startLessonCheckTimer` runs `_checkUpcomingLessons`
every 5 minutes (`engagement_scheduler.dart:155-161`). `_checkUpcomingLessons`
sends a lesson reminder for **every** incomplete lesson whose start is within
the next 30 minutes (`engagement_scheduler.dart:232-258`):

```dart
for (final lesson in lessons) {
  if (lesson.completed || lesson.endTime != null) continue;
  final diff = lesson.startTime.difference(now);
  if (diff.inMinutes > 0 && diff.inMinutes <= 30) {
    ... showLessonReminder(id: _notificationIdCounter++, ...)
  }
}
```

The 30-minute window is re-evaluated on every 5-minute tick and each
notification uses a fresh id (`_notificationIdCounter++`), so a single
lesson matches on every tick inside the window — at T-30, T-25, T-20, T-15,
T-10 and T-5 minutes — producing up to **six identical notifications** for
the same lesson, all of which stack in the notification shade (distinct
Android notification ids). There is no dedup of already-notified lessons.

## Steps to reproduce

1. Schedule a lesson starting 25 minutes from now (status not completed, no
   `endTime`).
2. Keep the app running; the lesson-check timer fires every 5 minutes
   (`_startLessonCheckTimer`, plus an immediate `_checkUpcomingLessons()` on
   `init`).
3. Watch the notifications: the same "upcoming lesson" notification appears
   once per tick (≈5 times for this lesson).

**Expected vs Actual**

- **Expected:** at most one reminder per upcoming lesson (or a deliberately
  bounded cadence, e.g. once at T-30 and once at T-5).
- **Actual:** up to 6 identical notifications per lesson, each with a distinct
  notification id, so they all appear separately.

## Code analysis

- `lib/core/services/engagement_scheduler.dart:155-161` — 5-minute periodic
  timer calling `_checkUpcomingLessons` (plus immediate call on `init`).
- `lib/core/services/engagement_scheduler.dart:240-253` — the loop notifies
  for any lesson with `0 < diff.inMinutes <= 30`; the same lesson satisfies
  this on every tick for 30 minutes.
- `lib/core/services/engagement_scheduler.dart:246` —
  `id: _notificationIdCounter++` gives each duplicate a new Android
  notification id, so the OS shows all of them instead of updating one.
- No state tracks which lessons have already been notified this window.

## Suggested approach

Deduplicate per lesson:

1. Keep a `Set<String> _notifiedLessonKeys` (key = lesson id or
   `startTime.millisecondsSinceEpoch`); only call `showLessonReminder` for
   keys not yet in the set, and clear entries once the lesson starts or
   completes (or at midnight).
2. Alternatively, narrow the match window so each lesson hits exactly one
   tick (e.g. `diff.inMinutes > 25 && diff.inMinutes <= 30`), or schedule
   the reminder once via `zonedSchedule` at the lesson start minus a lead
   time.
3. Add a unit test that invokes `_checkUpcomingLessons` repeatedly (simulating
   5-minute ticks) for a single upcoming lesson and asserts exactly one
   `showLessonReminder` call.
