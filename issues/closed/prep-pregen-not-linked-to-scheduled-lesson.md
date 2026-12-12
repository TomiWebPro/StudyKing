# Off-period lesson pre-generation is orphaned from the next scheduled lesson

Status: claimed by tomi-vision-solidifier at 2026-11-10T02:12:30Z
- **Vision ref:** `docs/vision_next_term.md` §4.1 ("Lesson pre-generation
  (blocks, examples, exercises, homework, recap scaffolds) ahead of each
  scheduled lesson" + "Live lessons consume pre-built plans, blocks, and
  knowledge — not raw reasoning from scratch"); §4.3 ("live lessons consume
  pre-built artefacts"); `agent_must_read.md` §32-45 ("dynamically generate the
  lesson plans and goals beforehand").
- **Closeness:** DRIFTING. The prep engine exists and is well-built
  (`PreGenerateLessonTool`, `IdleExecutor`, budget gates, lesson-ready
  notification, post-lesson enqueue), and `startLesson` *does* consume a
  pre-built lesson when `Session.lessonReady == true` with `lessonIds`. But the
  post-lesson prep path never attaches the lesson it generates to the next
  scheduled `Session`. It picks `getWeakTopics().first` instead of looking at
  the schedule and writes nothing back to `Session.lessonReady`/`lessonIds`, so
  the only code that ever marks a session ready is `PlannerService.scheduleLesson`
  — which generates the lesson *synchronously inside the live booking call*.
  Result: off-period prep produces a lesson nobody consumes, and the live
  booking path still burns a full lesson-generation call in front of the
  student. That is the exact inversion §4.1 asks us to fix.

- **Severity:** MAJOR (token economy + latency + prep/consume loop; degrades
  the flagship "prepared lessons" promise without crashing).

- **Affected area:** `lib/features/teaching/services/tutor_service.dart`
  (`generateNextTopicLesson` / `_enqueueNextTopicPrep`),
  `lib/features/planner/services/planner_service.dart` (`scheduleLesson`),
  `lib/core/data/models/session_model.dart` (`lessonIds` / `lessonReady`).

- **Description:** After a lesson ends, `TutorService._enqueueNextTopicPrep`
  enqueues `generateNextTopicLesson` on the `IdleExecutor` (good: off-period,
  budget-gated, notified). However that method:
  1. asks `MasteryGraphService.getWeakTopics` for the student's weakest topic —
     it never reads the student's scheduled lessons, so it can prepare a lesson
     for a topic that has no lesson booked (or omit the one that does);
  2. invokes `PreGenerateLessonTool`, which persists a `Lesson` and fires a
     "lesson ready" notification, but no caller records `lesson.id` on the
     upcoming `Session` (`lessonIds`) nor flips `lessonReady` to true;
  3. therefore `TutorService._loadPreGeneratedLesson` (guarded by
     `scheduledSession.lessonReady && scheduledSession.lessonIds.isNotEmpty`)
     never finds this artefact when the student later starts the scheduled
     lesson, and `startLesson` falls back to live plan generation.
  The only path that links a prepared lesson to a session is
  `PlannerService.scheduleLesson`, which awaits `lessonAgentService.generateLesson`
  inline during booking — i.e. heavy prep runs on the live path, blocking the
  mentor/booking interaction and spending live-window tokens (§4.1 "Live tasks
  stay lean").

- **Student impact:** A student schedules "Organic Chemistry — Monday 18:00"
  through the mentor. Either (a) they wait through a full lesson-generation LLM
  call while the chat sits there, or (b) if prep ran off-period, Monday's tutor
  still synthesises the lesson from scratch because the prepared lesson was
  never linked — same tokens, same latency, and the "lesson ready" notification
  points at a lesson the lesson screen cannot attach to the booking. Prep work
  is paid for twice.

- **Steps to reproduce (real journey):**
  1. Configure an LLM key; schedule a lesson with the mentor for tomorrow
     (confirmation flow) on topic T.
  2. Attend today's lesson on another topic and let it end so the off-period
     prep task runs (or let the app sit idle).
  3. Inspect the scheduled `Session` for tomorrow in the sessions box: it has
     `lessonReady == false` / empty `lessonIds`, even though a `Lesson` for a
     weak topic was persisted and a "lesson ready" notification fired.
  4. Start tomorrow's lesson from the lesson list → tutor generates the lesson
     plan live (extra LLM call) instead of reusing the pre-built blocks.

- **Expected per vision vs Actual in code:**
  - Expected: off-period prep targets the *next scheduled lesson*, persists the
    lesson, and marks that session `lessonReady` with its `lessonIds` so the
    live lesson reads the artefact and skips live plan generation.
  - Actual: prep targets `weakTopics.first` and never writes back to the
    session; only inline booking generation links a lesson.

- **Code analysis (file:line):**
  - `lib/features/teaching/services/tutor_service.dart:701` —
    `generateNextTopicLesson` chooses `weakTopics.first`, no schedule lookup.
  - `lib/features/teaching/services/tutor_service.dart:780` —
    `_enqueueNextTopicPrep` enqueues the above with `subjectId: session.subjectId`
    but no session id/target.
  - `lib/features/teaching/services/tutor_service.dart:848` —
    `_loadPreGeneratedLesson` requires `lessonReady && lessonIds` (the consume
    side is already correct).
  - `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:162` —
    notification fires for the generated lesson, but no session is updated.
  - `lib/features/planner/services/planner_service.dart:594,622-631` —
    the only `lessonReady: true` writer, and it generates the lesson inline
    during live booking.

- **Solidification criteria (student terms):**
  - When the student has an upcoming scheduled lesson that is not yet prepared,
    the post-lesson/off-period prep task pre-generates the lesson for **that
    session's topic**, persists it, and persists `lessonIds` + `lessonReady:
    true` on the session (logging a `w` if the session save fails).
  - Starting that lesson consumes the prepared blocks and performs **no** live
    lesson-plan generation (assertable via unchanged `llmService.chatCalls`).
  - When the prepared lesson already exists for the soonest upcoming session,
    prep skips instead of spending duplicate tokens.
  - When there is no upcoming scheduled lesson, the weak-topic fallback remains
    (no regression for ad-hoc practice).
  - Covered by unit tests in `test/features/teaching/services/tutor_service_test.dart`
    (schedule-targeted prep → session linked → `startLesson` reuses it;
    skip-when-ready; weak-topic fallback).
