# Proactive Engagement Nudges Are Computed for a Non-Existent "default" Student
Status: claimed by vision-solidifier at 2026-11-06T02:23:06Z
**Vision ref:** `agent_must_read.md` §49–71 (persistent mentor), §98–100
(proactively engage students with reminders, prompts, revision nudges,
accountability messaging). `docs/vision_next_term.md` §3 (mentor must have the
student's real history) and §4 (off-period prep/nudges must target the real
student).

**Closeness:** DRIFTING. The scheduler, nudge generators, welcome-back
backfill, and weekly digest all exist and are unit-tested, but in production
neither `EngagementScheduler` construction site passes an
`EngagementSchedulerConfig`, so the default `studentId: 'default'` is used.
Every scheduler-owned nudge is therefore attributed to a student id that is
never created (`StudentIdService` generates a UUID). The mentor UI loads nudges
by the real student id, so the student never sees them, while the weekly digest
is composed from empty stats. This is a wiring gap, not a missing feature:
the code path is correct once given the real id.

**Severity:** major (silent loss of all proactive mentor engagement).

**Affected area:** Core services / mentor engagement — `EngagementScheduler`,
`app_providers.engagementSchedulerProvider`, app startup wiring in `main.dart`.

**Description:** `EngagementScheduler` stores the target student only in
`EngagementSchedulerConfig.studentId` (default `'default'`). The production
constructor calls at `lib/main.dart:296` and
`lib/core/providers/app_providers.dart:77` omit `config:`, so:

- `_sendNudgeNotifications(_config.studentId)` computes overwork, revision,
  plan-adjustment, weak-topic, and adherence nudges for `'default'`
  (`lib/core/services/engagement_scheduler.dart:265,307`).
- `_backfillMissedChecks()` writes the welcome-back nudge for `'default'`
  (`:233-234`).
- `_sendWeeklyDigestIfDue()` composes the digest from `'default'` stats
  (`:704`), so a real student can receive a weekly digest reporting zero
  activity/hours/badges.

Only the mentor-service path (`_sendMentorNudges`) happens to use the real id,
because `MentorService` receives it separately in both wiring sites. The rest
is silently dead for real students.

**Student impact:** A student who studies >4h in a day gets no overwork
warning; a student who has not revised in a week gets no revision nudge;
adherence/plan-adjustment nudges never appear in the mentor inbox; the
welcome-back nudge after a break is lost; the weekly accountability digest
reports 0 hours/0 badges. The Settings → “Check nudges now” action has the same
defect.

**Steps to reproduce (real journey):**
1. Fresh install; complete onboarding so `StudentIdService` persists a UUID.
2. Log >4 hours of study today, or leave a weak topic untouched for 7 days.
3. Settings → tap “Check nudges now”.
4. Open Mentor: no overwork/revision nudge appears. Inspecting the
   `engagement_nudges` box shows records with `studentId == 'default'`.

**Expected per vision:** Proactive mentor messaging is addressed to the
persisted student (`StudentIdService`), so it appears in the mentor inbox and
notifications and is backed by that student's real stats.

**Actual in code:** Scheduler defaults to `EngagementSchedulerConfig(studentId:
'default')` at both production sites; only tests inject a real id.

**Code analysis (file:line):**
- `lib/core/services/engagement_scheduler.dart:31-37` — default config
  `studentId: 'default'`.
- `lib/core/services/engagement_scheduler.dart:115` — `_config = config ?? const
  EngagementSchedulerConfig()`.
- `lib/core/services/engagement_scheduler.dart:233-234,265,307,704` — all
  scheduler-owned checks use `_config.studentId`.
- `lib/main.dart:296-309` — scheduler constructed without `config`.
- `lib/core/providers/app_providers.dart:76-94` — reads the real `studentId`
  but does not pass it as config.

**Solidification criteria (student terms):**
- Both production construction sites pass
  `EngagementSchedulerConfig(studentId: <persisted id>)`; a provider test
  overrides the student-id provider with a fixed id and asserts the scheduler
  config resolves to that id (not `'default'`).
- Running the daily checks persists nudges that are queryable by that same
  student id, so they render in the mentor inbox.
- No change to scheduler nudge logic; only the id wiring is corrected.
