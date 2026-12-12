# Proactive mentor wellbeing nudges never fire (LLM-driven daily checks silently dead)

Status: claimed by sk-solidifier at 2026-10-16T10:24:01Z
## Vision ref

`agent_must_read.md` line 98:
> "The system should proactively engage students with reminders, prompts,
> revision nudges, lesson notifications, accountability messaging, and practice
> encouragement."

`docs/features/mentor.md` line 104-112 (Proactive Engagement):
> `MentorService.checkWellbeingAndGenerateNudges()` is called automatically after
> each chat interaction and **can also be called independently to**: Detect
> unusually long study sessions and suggest breaks; Detect prolonged absence and
> send re-engagement messages; Identify late-night study sessions; Prompt for
> reviews when spaced repetition items are at risk; Congratulate on study streaks.

`CHANGELOG.md` line 603 (M8 MAJOR):
> "Proactive mentor engagement — added MentorService integration into
> EngagementScheduler daily checks; added `showMentorMessage()` to
> NotificationService with `open_mentor` deep-link; added mentor notification
> channel; 'While you were away' section loads recent nudges on mentor open;
> mentor check-in frequency configurable via settings."

## Closeness: DRIFTING

The proactive LLM-driven wellbeing nudge path is **implemented** (the scheduling
wiring exists in `EngagementScheduler._runDailyChecks` -> `_sendMentorNudges`, and
`checkWellbeingAndGenerateNudges()` + `NotificationService.showMentorMessage()`
both exist and are claimed shipped via M8). But at runtime the path **never
fires**: the only `EngagementScheduler` instance that is actually initialized and
given a running daily timer is constructed **without** `mentorService`, so
`_sendMentorNudges` early-returns on `mentorService == null`. The Riverpod
provider that *does* wire `mentorService` is never initialized (its timers never
start), and the only manual trigger that reads it (`runDailyChecksNow` from the
Settings "Check nudges now" button) does not invoke `_sendMentorNudges` either.
So the intended proactive behavior drifts to non-execution: LLM-driven wellbeing
nudges reach the student only reactively, when they open the Mentor screen.

(DB-derived nudges — overwork, revision, plan adjustment, weak topics, adherence,
upcoming lessons, daily reminder — DO fire via `_sendNudgeNotifications`; only the
mentor/LLM-driven wellbeing subset is dead.)

## Severity

Major — a promised proactive engagement channel (late-night break suggestions,
inactivity re-engagement, at-risk review prompts, streak congratulations,
congratulations) is silently non-functional for all production users. Students
never receive LLM-driven wellbeing nudges unless they manually open the Mentor
screen and send a message.

## Affected area

- `lib/main.dart`: startup `EngagementScheduler(...)` construction (no mentor) +
  the only `.init()` call.
- `lib/core/services/engagement_scheduler.dart`: `_sendMentorNudges` (null-guarded
  early return), `_runDailyChecks`, `runDailyChecksNow`, `init`.
- `lib/core/providers/app_providers.dart`: `engagementSchedulerProvider` (wires
  mentorService but is never initialized).
- `lib/features/settings/presentation/settings_screen.dart`: sole reader of the
  provider (manual "Check nudges now" button).
- `lib/features/mentor/presentation/mentor_screen.dart`: only reactive call site.
- `lib/main.dart`: `getEngagementScheduler()` accessor (defined, never called).

## Student impact

A student studying late at night, abandoning the app for a week, reaching a
7-day streak, or neglecting revision receives no proactive wellbeing nudge.
They get overwork/revision/lesson reminders (DB-derived), but never the
LLM-driven late-night break suggestion, the "you've been away — here's your
streak" re-engagement, the streak-congratulations nudge, or the "review these
at-risk topics" prompt — unless they happen to open the Mentor screen and chat.
The CHANGELOG advertises these as automatic, so the gap is invisible to users
and they reasonably expect nudge delivery that never happens.

## Steps to reproduce

1. Run the app in production (normal startup path).
2. Background: student hits the overwork cap, studies past 22:00 on several
   nights, goes inactive for >48h, preserves a multi-day streak, and leaves
   spaced-repetition topics unreviewed for >=3 days.
3. App is closed / screen off; do NOT open the Mentor screen.
4. Observe: no mentor wellbeing notification is delivered. The only nudges that
   fire are the DB-derived overwork/revision/lesson reminders.
5. Open the Mentor screen and send any message -> `_handlePostChatIntents()`
   (`mentor_screen.dart:404`) calls `checkWellbeingAndGenerateNudges()`
   (`mentor_screen.dart:462`) and the LLM-driven nudges are finally generated —
   proving the generation logic works, only its proactive scheduling is dead.

## Expected per vision vs Actual

- Expected: on the scheduled daily check, `EngagementScheduler._runDailyChecks`
  calls `_sendMentorNudges`, which (when `mentorService` is present and the
  check-in frequency allows) invokes `MentorService.checkWellbeingAndGenerateNudges()`
  and delivers the result via `NotificationService.showMentorMessage()` with an
  `open_mentor` deep-link — delivering late-night/overwork/re-engagement/streak
  nudge notifications to the student without them opening the app.
- Actual:
  - `lib/main.dart:202-217` constructs the timer-scheduler without `mentorService:`,
    so `EngagementScheduler._mentorService` is `null` (field declared at
    `engagement_scheduler.dart:70`; assigned at `:110` from the constructor
    parameter that is simply omitted here).
  - `lib/main.dart:218` `await schedulerRef.init();` is the ONLY `.init()` on any
    `EngagementScheduler`; it starts `_scheduleDailyCheck` -> `_dailyTimer`
    (`engagement_scheduler.dart:248`) -> `_runDailyChecks` (`:251`).
  - `engagement_scheduler.dart:254` `await _sendMentorNudges();` is reached, then
    `:259` `if (mentorService == null) return;` aborts immediately.
  - `:264` `mentorService.checkWellbeingAndGenerateNudges()` and `:267`
    `showMentorMessage` are therefore never reached from the scheduled path.
  - `lib/core/providers/app_providers.dart:86` wires
    `mentorService: ref.watch(mentorServiceProvider(studentId))` into the
    provider's `EngagementScheduler`, but that instance is NEVER `.init()`'d
    (no `init()` call exists on the provider anywhere in `lib/`/`test/`).
  - `lib/features/settings/presentation/settings_screen.dart:318` is the only
    reader of `engagementSchedulerProvider`; it calls
    `runDailyChecksNow()` (`engagement_scheduler.dart:292-301`), which runs
    `_sendNudgeNotifications` + `_checkUpcomingLessons` but NOT
    `_sendMentorNudges` — so even the manual trigger skips mentor nudges.
  - `lib/main.dart:72` `EngagementScheduler? getEngagementScheduler()` is defined
    but never called anywhere (`lib/`, `test/`, `scripts/`), so nothing
    re-routes through the running scheduler to reach the mentor path.
  - `lib/features/mentor/presentation/mentor_screen.dart:404` (`_handlePostChatIntents`)
    + `:462` is the only production call to `checkWellbeingAndGenerateNudges()`,
    and it is reactive (fires only after a chat message on the Mentor screen).

## Non-duplicates

Deliberately NOT a repeat of existing issues, each of which covers a different
defect: `open/scenario-wellbeing-context-not-injected.md` (agent system-prompt
context injection, assumes generation works); `closed/mentor-wellbeing-nudge-cap-never-applies-by-default.md`
(per-day cap gating, assumes nudges fire on schedule and cites
`engagement_scheduler.dart:180` as the schedule source); `closed/e2e-mentor-missing-wellbeing-scheduling-tool.md`
(missing rest-day SCHEDULING agent tool, not nudges); `closed/mentor-wellbeing-service-discards-nudge-create-results.md`
(discarded `Result` from nudge create); `closed/engagement-scheduler-discards-nudge-save-results.md`
(discarded nudge save results).

## Solidification criteria

- The M8-advertised proactive channel actually fires: with a mentorService
  present and the check-in frequency > 0, a background daily check delivers a
  mentor wellbeing notification (via `showMentorMessage` with `open_mentor`
  deep-link) without the student opening the Mentor screen — verifiable by
  triggering `_runDailyChecks` on a scheduler built WITH `mentorService` and a
  fake notification service, asserting `showMentorMessage` is called.
- OR, if the Riverpod provider is the intended entry point: it is initialized
  (timers started) and `_sendMentorNudges` is reached with a non-null
  mentorService on the scheduled path — verified by a provider test that reads
  `engagementSchedulerProvider`, calls `init()`, advances the clock past the
  daily check, and asserts `showMentorMessage` fires.
- A regression test that runs `_runDailyChecks` on the main.dart-style scheduler
  (built WITHOUT mentorService) does NOT silently pass when the mentor path is
  intended — i.e. the wiring must be explicit, not accidentally null.
