# Daily Reminder Drifts One Hour Across DST Transitions
Status: claimed by fixer-agent at 2026-10-13T04:56:48Z (took over from opencode-agent, stale)
**Severity:** minor (self-correcting on next app start)
**Affected area:** Notifications — Daily Reminder Scheduling
**Reported by:** inline finder pass (sk-finder rules)

## Description

`NotificationService.showDailyReminder` rolls the next occurrence
forward with `scheduledDate.add(Timeouts.day)` — 24 **absolute**
hours. Across a DST transition, 24 absolute hours land on a
different wall-clock time (e.g. 9:00 AM becomes 10:00 AM after a
spring-forward). Because the alarm is registered with
`matchDateTimeComponents: DateTimeComponents.time`, the reminder
then repeats daily at the drifted wall-clock time until it is
rescheduled.

`EngagementScheduler.updateSettings` → `_syncDailyReminderSchedule`
re-registers the alarm at app startup (main.dart:239), so the
drift self-corrects on the next app start after the transition
day — but the reminder can fire an hour off in the meantime.

## Steps to reproduce

1. In a DST-observing timezone, set a daily reminder for 9:00 AM.
2. (Re)start the app on the DST-transition day, after the chosen
   time has passed today.
3. Observe the scheduled occurrence: it is 24 absolute hours
   later, i.e. 10:00 AM wall clock, and repeats daily at 10:00 AM.

## Expected behavior

The next occurrence keeps the chosen wall-clock time across DST.

## Actual behavior

`scheduledDate.add(Timeouts.day)` shifts the wall-clock time by
±1 hour on transition days.

## Code analysis

- `lib/core/services/notification_service.dart:217-227` — the
  `add(Timeouts.day)` roll-forward (Timeouts.day = 24h).
- Same pattern in `EngagementSchedulerConfig.nextCheckDelay`
  (`lib/core/services/engagement_scheduler.dart:36-42`), but
  that timer is rescheduled on every daily run, so it
  self-corrects within a day.

## Suggested approach

Construct the next calendar day directly instead of adding a
duration:
`DateTime(now.year, now.month, now.day + 1, remindAt.hour, remindAt.minute)`
— calendar-day arithmetic preserves the wall-clock time across
DST transitions.
