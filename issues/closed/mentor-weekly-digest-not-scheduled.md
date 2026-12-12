# Weekly digest (accountability messaging) never scheduled or triggered as a notification

Status: claimed by vision-solidifier at 2026-10-23T01:10:34Z (took over from sk-vision-solidifier, stale)
- **Vision ref:** `agent_must_read.md` line 98: "The system should proactively
  engage students with reminders, prompts, revision nudges, **lesson
  notifications, accountability messaging**, and practice encouragement."
  `docs/features/mentor.md` lines 104-112: the mentor "proactively engages
  students through `MentorWellbeingService.checkWellbeingAndGenerateNudges()`"
  with overwork / revision / inactivity / streak nudges. `docs/vision_next_term.md`
  §4.2: quiet-hours / background prep implies off-period proactive engagement.

## Closeness: MISSING (gap in proactive engagement)

The `EngagementScheduler` (built in `main.dart:313`, the only scheduler that is
`.init()`'d) correctly runs daily checks — `_runDailyChecks()` calls
`_sendNudgeNotifications` and `_sendMentorNudges` end-to-end
(`engagement_scheduler.dart:251-255,253-264`) — so daily wellbeing nudges are
wired and fire while the app is alive. However, the **weekly digest** method
exists as dead code: `getWeeklyDigest()` (`engagement_scheduler.dart:637`) builds
a digest message from overall stats, accuracy, hours, weak-topic count, and badge
count (via `_tracker`, `_masteryService`, locale-formatted output), but is never
invoked from any scheduler, timer, or notification flow. A grep across `lib/`
finds zero call sites outside the method definition; the only reference in
tests is `engagement_scheduler_test.dart:986` which unit-tests the method in
isolation. The `_runDailyChecks()` method (line 251-255) and
`_startLessonCheckTimer()` (line 239-244) never call `getWeeklyDigest()`, and
there is no weekly timer, no weekly `Timer.periodic`, and no periodic
background job that would invoke it. The weekly accountability digest — a core
"accountability messaging" promise from the vision line 98 — is therefore never
delivered to the student at all, regardless of app state.

## Severity

`MAJOR` — the vision explicitly promises "accountability messaging" as part of
proactive engagement, and a weekly digest is the canonical accountability
artifact (week-in-review: how much you studied, what's weak, what badges you
earned). Without it, students miss the longitudinal feedback loop that the
vision describes.

## Affected area

`lib/core/services/engagement_scheduler.dart` (digest method exists but is never
scheduled/triggered),
`lib/core/services/notification_service.dart` (no weekly-digest notification
method wired to it),
`lib/l10n/generated/app_localizations.dart` (`nudgeWeeklyDigest` locale string
exists but is only reachable from the dead-code method).

## Description

`EngagementScheduler.getWeeklyDigest(String studentId)` returns a
`Future<Result<String>>` containing a localized digest string, but:
1. It is never called from `_runDailyChecks()`, `_startLessonCheckTimer()`,
   `_sendMentorNudges()`, or any timer/future in the class.
2. There is no `showWeeklyDigest()` or equivalent method on `NotificationService`
   to surface the digest as a notification.
3. No weekly scheduling mechanism (e.g., a `Timer.periodic` that fires once
   per week, or a zoned alarm) exists anywhere in the codebase.

Contrast with upcoming-lesson reminders: `scheduleLessonReminder`
(`notification_service.dart:490`) IS wired from `planner_service.dart:680` via a
zoned scheduled alarm, so upcoming-lesson notifications actually work. But the
weekly digest has no equivalent scheduling bridge.

## Student impact

A student who studies for weeks with StudyKing will never receive a weekly
"week-in-review" notification summarizing their accuracy, study hours, weak
topics, and newly earned badges. The vision's "accountability messaging" promise
is unfulfilled — students get daily nudges but no longitudinal feedback that
reinforces progress, identifies weak areas, or celebrates milestones over a
weekly cadence. This is especially important for students who check their
phone infrequently or rely on notification prompts to stay consistent.

## Steps to reproduce (student journey)

1. Student uses StudyKing daily for a week, completing lessons, practice, and
   prep tasks.
2. Student expects a weekly digest notification (the vision's accountability
   messaging) summarizing the past week's study time, accuracy, weak topics,
   and badges earned.
3. No notification ever arrives, even on the app's weekly anniversary of
   first use.

## Expected per vision vs Actual in code

- **Expected (vision line 98):** student receives a weekly digest notification
  with accountability messaging (study hours, accuracy, weak topics, badges).
- **Actual:** `getWeeklyDigest()` (`engagement_scheduler.dart:637`) is dead code
  — never called from any scheduler, timer, or notification flow. No
  `showWeeklyDigest` method exists on `NotificationService`. The only reference
  to `getWeeklyDigest` outside its definition is
  `engagement_scheduler_test.dart:986`.

## Code analysis

- `lib/core/services/engagement_scheduler.dart:637-661` — `getWeeklyDigest`
  method exists and builds a localized digest string, but is never called.
- `lib/core/services/engagement_scheduler.dart:251-255` — `_runDailyChecks()`
  calls `_sendNudgeNotifications` and `_sendMentorNudges` but NOT
  `getWeeklyDigest`.
- `lib/core/services/engagement_scheduler.dart:239-244` —
  `_startLessonCheckTimer()` runs every 5 minutes; checks upcoming lessons but
  never weekly digest.
- `lib/core/services/engagement_scheduler.dart:73-74` — only
  `_dailyTimer`/`_lessonCheckTimer` exist; no weekly timer field.
- `lib/core/services/engagement_scheduler.dart:667-670` — `dispose()` cancels
  only daily and lesson timers; no weekly timer to cancel.
- `lib/core/services/notification_service.dart:543-564` — `showLessonReady`
  exists (lesson-ready notification); no `showWeeklyDigest` sibling exists.
- `lib/l10n/generated/app_localizations.dart:5547` — `nudgeWeeklyDigest` locale
  string exists but is only reachable through the dead-code `getWeeklyDigest()`.

## Solidification criteria (student-facing "done")

1. `EngagementScheduler` schedules a weekly digest: a once-per-week trigger
   (e.g., a `Timer.periodic` with 7-day period aligned to the student's
   first-launch day, or a zoned recurring alarm) that calls
   `getWeeklyDigest()` and posts the digest text via a new
   `NotificationService.showWeeklyDigest()` (or equivalent) notification.
2. The weekly notification is scheduled even when the app is backgrounded
   (reuse the zoned alarm pattern from `scheduleLessonReminder` at
   `planner_service.dart:680`).
3. A test asserting: after 7 days of daily scheduler ticks, a weekly digest
   notification is posted exactly once (not daily, not zero times).
4. Student can configure weekly-digest on/off in settings (reuse the
   notification-category toggle pattern from
   `engagement_scheduler.dart:294` `_isNotificationEnabled`).

## Solidified (vision-solidifier)

The weekly digest is now a real, student-visible accountability message:

- `EngagementScheduler` runs `_sendWeeklyDigestIfDue()` at init (catch-up after
  the app was closed), on every daily check, and on manual
  `runDailyChecksNow()`. Cadence is once per seven calendar days, persisted in
  the settings box (`weekly_digest_last_sent`) so restarts do not duplicate it.
- A brand-new student gets a baseline on first run instead of a bogus day-one
  "weekly" digest; a failed notification is retried on the next daily check
  instead of skipping the week.
- `NotificationService.showWeeklyDigest()` posts it with the fixed
  `NotificationIds.weeklyDigest` id (a new week replaces the old digest).
- Settings now has a **Weekly digest** toggle
  (`SettingsBox.weeklyDigestEnabled` → `SettingsUpdate` → repository →
  scheduler gate), so the student can turn accountability messaging off.
- Localized title/label/description added for `en` and `es`.

Evidence: `test/core/services/engagement_scheduler_test.dart` (baseline,
once-per-7-days, no repeat in-week, disabled, failure retry),
`test/features/settings/data/repositories/settings_repository_hive_test.dart`
(toggle persists), `test/features/settings/presentation/settings_screen_weekly_digest_test.dart`
(toggle visible/persisted). `flutter analyze` has no errors; the affected test
files pass.
