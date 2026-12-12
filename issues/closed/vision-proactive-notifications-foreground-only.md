# Proactive engagement notifications and lesson reminders never fire while the app is backgrounded or terminated (foreground-only Timer + immediate `plugin.show`, no background-execution plugin)

Status: claimed by sk-vision-solidifier at 2026-10-19T22:39:22Z
## Vision ref

`agent_must_read.md` line 98:

> "The system should proactively engage students with reminders, prompts,
> revision nudges, **lesson notifications**, accountability messaging, and
> practice encouragement."

`agent_must_read.md` line 49-68 (Mentor / Assistance Mode): the assistant
"exists to support the student outside of lessons" and should "schedule
lessons, rescheduling classes," and should "feel like a persistent mentor."

`docs/features/mentor.md` lines 104-112 (Proactive Engagement): "The mentor
proactively engages students through
`MentorWellbeingService.checkWellbeingAndGenerateNudges()`": overwork nudges,
late-night nudges, revision nudges, inactivity nudges, streak nudges — "stored in
the `EngagementNudgeRepository`".

`docs/vision_next_term.md` §4.2: "Quiet-hours" / background prep — implies the
off-period queue runs independently of the foreground app.

## Closeness: DRIFTING (with a NEW structural defect)

The proactive-engagement *wiring* is complete and the closed issue
`mentor-proactive-wellbeing-nudge-not-fired` was correctly resolved: the running
`EngagementScheduler` (built in `main.dart:313`) is the only scheduler that is
`.init()`'d, it is the only one that owns the daily `Timer`, and today it DOES
call `_sendMentorNudges` -> `mentorService.checkWellbeingAndGenerateNudges`
(`engagement_scheduler.dart:254,264`) with the mentor service non-null
(`runDailyChecksNow` in the current tree also calls `_sendMentorNudges`, so the
foreground path is wired end-to-end).

However the *journey* still fails for a real student: every proactive delivery
mechanism below is gated on **foreground-only** `dart:async Timer` ticks and
displays via **immediate** `plugin.show`. There is no
`workmanager`/`background_fetch`/`android_alarm_manager` in `pubspec.yaml`, so no
Dart code runs while the app is backgrounded or terminated. The only
OS-scheduled, background-surviving notification is the generic daily *reminder*
(`showDailyReminder` uses `zonedSchedule`, `notification_service.dart:258`).
Everything a student would recognize as "the mentor reached out to me" — overwork
breaks, revision prompts, weak-topic/ plan-adjustment nudges, mentor check-ins,
and crucially **upcoming-lesson reminders** — is never scheduled to fire on the
device while the app is away. So the promised proactive engagement is
effectively foreground-only: a student only ever receives nudges if they happen
to have the app open at 09:00 (the daily `Timer`) or within 30 min of a lesson
while the 5-min lesson `Timer` is ticking.

This is NOT a re-file of the closed
`mentor-proactive-wellbeing-nudge-not-fired` (which was narrowly the mentor
service being `null` on the scheduler) nor of `lesson-reminder-sends-duplicate-
notifications` (which added `_notifiedLessonKeys` to stop stacking dupes): both
are resolved and both still assume a *foreground* tick. This issue is the
background-execution gap *behind* those foreground paths.

## Severity

Major — breaks two explicitly promised proactive journeys for every student who
is not actively in the app: (1) **"lesson notifications"** (`agent_must_read.md:98`)
— a scheduled lesson is not announced when the student is away from the app, so
lesson attendance silently drops; (2) wellbeing/mentor nudges ("take a break",
"review these topics", "you've been away") only materialize when the student
already happens to be inside the app, defeating the "proactive mentor" promise
and the overwork-protection purpose of the overwork nudge.

## Affected area

- `lib/core/services/notification_service.dart`
  - `showNotification()` → `plugin.show(id, title, body, details, payload: payload)` at `:182` (immediate, foreground-only display).
  - `showLessonReminder(:370)` → calls `showNotification` (`:380`).
  - `showOverworkWarning(:316)`, `showRevisionNudge(:293)`, `showPlanAdjustmentSuggestion(:348)`, `showLowMasteryWarning(:395)`, `showMentorMessage(:489)` → all call `showNotification` (immediate).
  - `showDailyReminder(:225)` is the ONLY method using `plugin.zonedSchedule(...)` at `:258` (OS-scheduled, survives background).
- `lib/core/services/engagement_scheduler.dart`
  - `_dailyTimer = Timer(_config.nextCheckDelay, _runDailyChecks)` at `:248` (foreground `Timer`).
  - `_lessonCheckTimer = Timer.periodic(const Duration(minutes: 5), ...)` at `:241` (foreground `Timer`).
  - `_runDailyChecks(:251)` drives `_sendNudgeNotifications(:364)` + `_sendMentorNudges(:257)` → `_sendOverworkNudges(:372)` / `_sendRevisionNudges(:399)` / `_sendPlanAdjustmentNudges(:430)` / `_sendWeakTopicNudges(:458)` / `_sendAdherenceNudges(:479)` / `_sendMentorNudges(:257)` → all end in immediate `showNotification`.
  - `_checkUpcomingLessons(:317)` (5-min foreground tick) → `showLessonReminder(:346)`.
- `lib/core/services/llm_agent/idle_executor.dart:115-118` — `startIdleMonitoring` also uses `Timer.periodic` (foreground), so off-period prep itself is subject to the same no-background-execution limitation (reinforcing that "prepare while I'm away" does not run while the student is away).
- `lib/main.dart:313` — `await schedulerRef.init();` is the only `EngagementScheduler.init()`; `_dailyTimer`/`_lessonCheckTimer` are in-memory foreground timers.
- `pubspec.yaml` — dependency list has no background-execution plugin (`workmanager`, `background_fetch`, `android_alarm_manager`, `flutter_background` etc.).

## Student impact

A student schedules a lesson, leaves home, and studies with the app in their
pocket (or the app is killed by the OS to save memory). Expected per vision §98:
they still receive an upcoming-lesson notification ~30 min beforehand and
overwork/revision/mentor wellbeing nudges. Actual: because the daily check and
the 5-min lesson check both run on foreground `Timer`s and display via
`plugin.show`, **no notification is delivered while the app is backgrounded or
terminated** — the student misses the lesson and gets no wellbeing/mentor
engagement until they happen to reopen the app (and only then if a `Timer`
happens to tick). Proactive engagement is therefore reactive in practice.

## Steps to reproduce (real journey)

1. Fresh production install; complete onboarding; enable Study reminders + lesson
   notifications in Settings.
2. Schedule a lesson for the near future (e.g. 30–40 min out) via the planner.
3. Force-quit / background the StudyKing app and switch to another app (or turn
   the screen off / let the OS reclaim memory).
4. Wait past the lesson start time and beyond the 5-min lesson-check window.
5. Observe: no upcoming-lesson notification is delivered on the device. Open the
   app — only now, if a foreground `Timer` tick is due, is the lesson
   notification even considered. Same experiment for an overwork cap / overdue
   revision: no proactive nudge lands while the app is away.

## Expected per vision vs Actual in code

- Expected (`agent_must_read.md:98`): the system proactively pushes reminders,
  revision nudges, and lesson notifications to the student as OS-level
  scheduled notifications that fire on the device regardless of app state.
- Actual: proactive nudge content is computed and shown *only* inside
  foreground `Timer` callbacks (`:248`, `:241`) using
  `plugin.show` (`:182`); there is no background task or OS-scheduled
  (`zonedSchedule`/`periodicallyShow`) equivalent for any nudge type or for
  lesson reminders. Only the generic daily *reminder* is OS-scheduled
  (`showDailyReminder` `:258`).

## Code analysis (file:line)

- No background-execution dependency: `pubspec.yaml` has no
  `workmanager`/`background_fetch`/`android_alarm_manager`/`flutter_background`.
- Daily nudges run only on a foreground timer:
  `engagement_scheduler.dart:248` (`_dailyTimer = Timer(..., _runDailyChecks)`),
  `:251-255` (`_runDailyChecks` → `_sendNudgeNotifications` + `_sendMentorNudges`),
  `:254,264` (`_sendMentorNudges` → `mentorService.checkWellbeingAndGenerateNudges`),
  `:364` (`_sendNudgeNotifications`).
- Lesson reminders run only on a foreground 5-min timer:
  `engagement_scheduler.dart:241` (`_lessonCheckTimer = Timer.periodic(...)`),
  `:317-362` (`_checkUpcomingLessons` → `showLessonReminder`),
  `:346` (`showLessonReminder` call).
- All of the above ultimately call `showNotification` → immediate
  `plugin.show` (`notification_service.dart:182`); only `showDailyReminder`
  uses `zonedSchedule` (`notification_service.dart:258`).
- Only `EngagementScheduler.init()` is ever called (`main.dart:313`);
  `getEngagementScheduler()` (`main.dart:74`) is defined but unused, so there is
  no background entry point that re-runs the checks.

## Non-duplicates

Distinct from: `closed/mentor-proactive-wellbeing-nudge-not-fired.md` (mentor
service wiring / null guard — now resolved); `closed/lesson-reminder-sends-
duplicate-notifications.md` (duplicate stacking — now resolved via
`_notifiedLessonKeys`); `closed/daily-reminder-toggle-never-schedules-or-
cancels-alarm.md` (generic daily *reminder* alarm — the only OS-scheduled item,
and exactly the narrow exception this issue is about). This issue covers the
*family* of proactive notifications + lesson reminders that are NOT OS-scheduled.

## Solidification criteria (what done looks like for a student)

A real student who backgrounds or terminates the app still receives, as OS-level
scheduled notifications: (a) an upcoming-lesson reminder ~30 min before a
scheduled lesson, and (b) a wellbeing nudge (overwork / revision / weak-topics
/ plan-adjustment / mentor check-in) at the scheduled daily check time —
deliverable even when the Dart isolate is not running. Concretely:

- Schedule lesson reminders with `zonedSchedule` (+ `matchDateTimeComponents`/a
  one-shot `TZDateTime`) at lesson-booking time so they survive app
  background/termination; OR add a background-execution plugin
  (`workmanager`/`background_fetch`/`android_alarm_manager`) that runs
  `_runDailyChecks` + a deferred nudge computation off-period and lets those
  notifications be shown from the background isolate (Android) / background
  task.
- Add a test that, with the app not in the foreground, the scheduled
  lesson-reminder / daily-nudge `zonedSchedule` invocation is registered for the
  correct future instant (assert `zonedSchedule` was called with a
  `TZDateTime` after now and the right channel id), independent of any
  foreground `Timer`.
- Until then, document the limitation so students do not believe
  "lesson notifications" fire while the app is away.
