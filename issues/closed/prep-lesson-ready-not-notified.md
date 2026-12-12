# Pre-generated lesson is ready but student is never notified (showLessonReady never called)

Status: claimed by vision-solidifier at 2026-10-21T09:06:04Z (took over from tomi@Automation:pid453252, stale)
- **Vision ref:** `docs/vision_next_term.md` §0 (token principle): "Live lessons
  consume pre-built plans, blocks, examples, exercises, homework, recap
  scaffolds — not raw reasoning from scratch." §4.1: "Lesson pre-generation
  (blocks, examples, exercises, homework, recap scaffolds) ahead of each
  scheduled lesson." §4.3: `PreGenerateLessonTool` is a listed prep tool.
  `docs/features/settings.md:69`: "Lesson notifications" feature is listed in
  settings but there is no wiring to notify when a pre-generated lesson becomes
  available. `agent_must_read.md` line 98: "lesson notifications" — proactive
  engagement promise.

## Closeness: MISSING (gap in prep-to-live handoff)

The `PreGenerateLessonTool` (`pre_generate_lesson_tool.dart:15`) is fully built
and tested: it respects per-subject opt-in (line 85-101), respects the prep
budget (line 104-116), creates an `LlmTask` for token tracking (line 118-124),
calls `LessonAgentService.generateLesson` (line 127-140), and returns the
lesson ID + block count in its result map (line 153-158). The
`TutorService.generateNextTopicLesson()` calls this tool when a lesson is
scheduled (`tutor_service.dart:714-721`), and the planner sets
`lessonReady: true` when a lesson is stored
(`planner_service.dart:628-633`). However, when a lesson completes
pre-generation during off-periods, **no notification is sent** to tell the
student their lesson is ready to start. The `NotificationService.showLessonReady`
method (`notification_service.dart:543-564`) exists and is fully implemented —
it posts to the lessons notification channel with a localized "ready to continue
learning" title and "lesson ready body" message — but it has **zero call sites**
in production code. A grep across `lib/` finds no invocation outside the method
definition and the unit test at `notification_service_test.dart:735`. The
`PreGenerateLessonTool` does not even depend on `NotificationService`, and
`TutorService`/planner never call `showLessonReady` after generating a lesson.
Upcoming-lesson reminders DO work (`scheduleLessonReminder` at
`notification_service.dart:490` is called from `planner_service.dart:680`), but
the "lesson ready" notification (pre-generated lesson available to start now) is
entirely absent.

## Severity

`MAJOR` — the vision explicitly lists "lesson notifications" as a feature
(`docs/features/settings.md:69`) and "lesson notifications" as a proactive
engagement promise (`agent_must_read.md` line 98). Students who schedule lessons
with off-period pre-generation (the core token-economy promise of §4.1/§4.3)
will never know their lesson material is ready — defeating the purpose of
pre-generating during off-periods.

## Affected area

`lib/core/services/notification_service.dart:543-564` — `showLessonReady`
exists but is never called.
`lib/features/mentor/services/tools/pre_generate_lesson_tool.dart` — generates
lesson, returns result, but has no `NotificationService` dependency and never
notifies.
`lib/features/teaching/services/tutor_service.dart:714-721` — calls
`_preGenerateLessonTool.execute()` but does not check for success and call
`showLessonReady`.
`lib/features/planner/services/planner_service.dart:628-633` — sets
`lessonReady: true` but never calls `showLessonReady`.

## Description

When `PreGenerateLessonTool.execute()` completes successfully and a lesson with
structured blocks is stored (via `LessonAgentService.generateLesson`), the
`NotificationService.showLessonReady()` method — which takes `topicTitle` and
`lessonId` and posts a localized "ready to continue learning" notification to the
lessons channel — should be invoked so the student knows their pre-built lesson
is available. It is not. The `PreGenerateLessonTool` lacks a
`NotificationService` dependency entirely (its constructor only takes
`LessonAgentService`, `LlmTaskManager`, `LlmUsageMeter`, and `PrepBudgetService`
at `pre_generate_lesson_tool.dart:24-32`), and no upstream caller
(`TutorService`, `PlannerService`, or `IdleExecutor`) calls
`showLessonReady` after the tool returns a successful result.

## Student impact

A student schedules a lesson for tomorrow morning. Overnight,
`PreGenerateLessonTool` runs during off-periods and builds all the slides,
examples, exercises, homework, and recap — exactly as the vision's token
principle intends. But when the student opens the app in the morning, there is
no notification telling them "Your lesson on Organic Chemistry Chapter 3 is
ready — start anytime." The student discovers the pre-built content only by
chance (navigating to the lesson list), so the proactive engagement and the
value proposition of off-period prep remain invisible. The "lesson
notifications" feature listed in settings (`docs/features/settings.md:69`) is
effectively a phantom.

## Steps to reproduce (student journey)

1. Student schedules a lesson for a future topic.
2. Off-period prep runs `PreGenerateLessonTool` overnight (Quiet hours end,
   budget available, device idle).
3. `LessonAgentService.generateLesson` stores a fully structured lesson with
   `lessonReady: true` (`planner_service.dart:631` / `tutor_service.dart:714`).
4. Student expects a "lesson ready" notification ("ready to continue learning")
   from the lessons notification channel.
5. No notification ever arrives. Student only discovers the pre-built lesson by
   manually navigating to the lesson list.

## Expected per vision vs Actual in code

- **Expected (§4.1/§4.3 + line 98):** when a pre-generated lesson is stored,
  `showLessonReady()` is called to post a notification to the student that their
  lesson material is ready to start.
- **Actual:** `showLessonReady()` (`notification_service.dart:543`) has zero
  call sites in `lib/`. `PreGenerateLessonTool` has no `NotificationService`
  dependency. `TutorService` and `PlannerService` set `lessonReady: true` but
  never notify.

## Code analysis

- `lib/core/services/notification_service.dart:543-564` — `showLessonReady`
  method fully implemented (posts to `NotificationChannelIds.lessons` with
  `l10n.readyToContinueLearning` title and `l10n.lessonReadyBody(topicTitle)`
  body, payload `lesson_$lessonId`), but NEVER called.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:24-32` —
  constructor takes no `NotificationService`; `execute()` returns lesson data
  (line 153-158) but never notifies.
- `lib/features/teaching/services/tutor_service.dart:714-721` — calls
  `execute()`; returns result; never calls `showLessonReady`.
- `lib/features/planner/services/planner_service.dart:628-633` — sets
  `lessonReady: true`; never calls `showLessonReady`.
- `lib/features/planner/services/planner_service.dart:649-650` — DOES call
  `scheduleLessonReminder` (OS-level alarm for upcoming lessons), proving the
  pattern exists for a sibling notification, but `showLessonReady` (for
  pre-generated lessons available NOW) is not invoked.
- `test/core/services/notification_service_test.dart:735` — unit test for
  `showLessonReady` exists but only tests the method in isolation; no
  integration test asserts it is called after lesson pre-generation.

## Solidification criteria (student-facing "done")

1. `PreGenerateLessonTool` (or its upstream caller) calls
   `NotificationService.showLessonReady(topicTitle, lessonId)` when
   `PreGenerateLessonTool.execute()` returns `success: true` with a `lessonId`.
2. The `showLessonReady` notification carries `payload: 'lesson_$lessonId'` so
   tapping it deep-links to the lesson screen.
3. A test asserting: after `PreGenerateLessonTool.execute()` succeeds,
   `showLessonReady` is invoked exactly once with the correct `topicTitle` and
   `lessonId` (use a fake `NotificationService` per `AGENTS.md` hand-written-fake
   convention).
4. The existing `lesson-reminder-sends-duplicate-notifications.md` concern (if
   it were still open) does not regress: `showLessonReady` is idempotent per
   `lessonId` (notification ID derived from lesson ID, not a monotonic counter).
