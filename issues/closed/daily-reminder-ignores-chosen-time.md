# `showDailyReminder` ignores the user's chosen time — `scheduledDate` is computed then discarded

**Severity:** medium
**Affected area:** Notifications — `lib/core/services/notification_service.dart` (`showDailyReminder`)
**Reported by:** codebase audit (issue-finder)

## Description

The daily reminder setting lets the user pick a time of day
(`lib/features/settings/presentation/settings_screen.dart:800-822`,
`_showDailyReminderTimePicker` → `showDailyReminder(remindAt: picked)`).
Inside `showDailyReminder`, the next occurrence of that time is computed into
`final now` / `var scheduledDate` (`notification_service.dart:195-205`,
rolling to tomorrow when the time already passed today) — but
`scheduledDate` is **never used**. The method then calls
`plugin.periodicallyShow(id, title, body, RepeatInterval.daily, details, ...)`
(`notification_service.dart:207-214`).

`periodicallyShow` has no time-of-day parameter: it repeats every 24 hours
**from the moment of scheduling**. The user's `remindAt` therefore has no
effect on when the notification fires. The dead `scheduledDate` computation
(including the `isBefore(now)` roll-to-tomorrow branch) is strong evidence
the intent was to schedule at that wall-clock time, but it was never wired
into the plugin call.

## Steps to reproduce

1. Open Settings → Daily reminder time picker, choose 09:00 (any time other
   than the current time), confirm.
2. `_showDailyReminderTimePicker` calls
   `NotificationService.showDailyReminder(id: 9999, ..., remindAt: picked)`.
3. Observe when the notification is delivered.

**Expected vs Actual**

- **Expected:** the reminder is delivered daily at the chosen time-of-day
  (e.g. 09:00).
- **Actual:** the reminder repeats every 24 h anchored at scheduling time
  (enabled at 15:30 → fires at 15:30 every day) and never at 09:00;
  `remindAt` is effectively ignored, and `scheduledDate` is dead code.

## Code analysis

- `lib/core/services/notification_service.dart:195-205` — `scheduledDate`
  (next occurrence of `remindAt`, rolled to tomorrow if already past) is
  computed and then never referenced again.
- `lib/core/services/notification_service.dart:207-214` —
  `plugin.periodicallyShow(..., RepeatInterval.daily, ...)` schedules a
  24 h repeating alarm from now; `remindAt` is not passed.
- `lib/features/settings/presentation/settings_screen.dart:800-822` — caller
  persists `dailyReminderHour/Minute` and passes the picked `TimeOfDay` as
  `remindAt`, confirming the time-of-day contract callers rely on.
- `test/core/services/notification_service_test.dart:92-110` — existing tests
  only assert `Result` success/failure; the scheduling semantics (that the
  alarm lands at `remindAt`) are untested, which is why the regression went
  unnoticed.

## Suggested approach

Schedule at the wall-clock time of day:

1. Use `plugin.zonedSchedule(id, title, body, tz.TZDateTime.from(scheduledDate, local), details, androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, matchDateTimeComponents: DateTimeComponents.time)`
   (requires the `timezone` package initialization, which the app already
   needs for exact alarms). `matchDateTimeComponents: DateTimeComponents.time`
   makes the alarm recur daily at that time-of-day.
2. Reuse the already-computed `scheduledDate` (converted to `TZDateTime`) so
   the dead code becomes the actual schedule target.
3. Add a unit test that mocks the platform channel and asserts the scheduled
   method receives a date whose hour/minute equal `remindAt` (not "now").
