# startLesson discards pre-generated lessons — live lessons synthesize from scratch, ignoring planner's lessonReady/lessonIds

Status: claimed by agent@studyking at 2026-10-20T03:24:11Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Lesson pre-generation (blocks, examples, exercises, homework, recap scaffolds) ahead of
> each scheduled lesson."

> "Live tasks stay lean: conversational delivery, adaptive explanation, answer review,
> encouragement — reading pre-built artefacts, not synthesising the course from zero."

`docs/vision_next_term.md` §4.3:
> "Live lessons consume pre-built plans, blocks, variants, and knowledge — not raw
> reasoning from scratch."

`agent_must_read.md` §33:
> "dynamically generate the lesson plans and goals beforehand"

## Closeness: DRIFTING

The off-period preparation infrastructure is in place: `PlannerService.scheduleLesson()`
pre-generates a lesson via `LessonAgentService.generateLesson()` and stores
`lessonReady: true` with `lessonIds: [lesson.id]` on the `Session`
(`planner_service.dart:620-633`). The `LessonListScreen` even reads `session.lessonIds`
(`lesson_list_screen.dart:87`) to display completion status. `PreGenerateLessonTool` is wired
into `TutorService` with budget enforcement (`pre_generate_lesson_tool.dart`,
`tutor_service.dart:63,111,543`).

However, when a student actually starts a lesson, `TutorService.startLesson()`
(`tutor_service.dart:131-271`) **never consults** the scheduled session's `lessonReady` flag
or `lessonIds`. It loads the session at `tutor_service.dart:157-169` but only copies
`status: SessionStatus.inProgress` — the pre-generated lesson ID is never read or looked up.
`startLesson` then calls `ConversationManager.generateLessonPlan()`
(`tutor_service.dart:215-217`), which always invokes `_llmService.chat()`
(`conversation_manager.dart:163`) to produce a fresh plan from scratch. A brand-new `Lesson`
is created from the freshly-generated plan (`tutor_service.dart:230-256`), duplicating work
the planner already spent tokens on ahead of time.

This means the "preparation dominates tokens" thesis is partially inverted: the planner spends
tokens pre-generating lessons during off-periods, but those lessons are silently discarded
when the student starts the lesson, and fresh generation happens live.

## Severity

Major — undermines the core "preparation dominates tokens" thesis; the student pays for
pre-generated content that is never consumed.

## Affected area

- `lib/features/teaching/services/tutor_service.dart` — `startLesson()` (lines 131-271)
- `lib/features/planner/services/planner_service.dart` — `scheduleLesson()` stores `lessonReady`/`lessonIds` (lines 594-657)
- `lib/features/teaching/services/conversation_manager.dart` — `generateLessonPlan()` always calls LLM (lines 154-198)
- `lib/features/lessons/presentation/lesson_list_screen.dart` — reads `session.lessonIds` for status display but not for consumption (lines 69-95)
- `lib/core/data/models/session_model.dart` — `lessonReady` and `lessonIds` fields (lines 108-109, 205-206)

## Description

1. `PlannerService.scheduleLesson()` (`planner_service.dart:620-646`): when `lessonAgentService`
   is available, calls `lessonAgentService!.generateLesson()` which generates real lesson
   blocks (slides, examples, exercises, homework, recap) and persists them. The session is
   saved with `lessonReady: true` and `lessonIds: [lesson.id]` (`planner_service.dart:628-633`).

2. `TutorService.startLesson()` (`tutor_service.dart:131-271`): receives
   `scheduledSessionId`, loads the session at `tutor_service.dart:157-169`, but only copies
   `status: SessionStatus.inProgress`. Neither `lessonReady` nor `lessonIds` is read.

3. `startLesson` always calls `manager.generateLessonPlan()` (`tutor_service.dart:215-217`),
   which calls `_llmService.chat()` (`conversation_manager.dart:163`) to generate a fresh
   plan. A new `Lesson` is created from this plan (`tutor_service.dart:230-256`), and the
   pre-generated lesson stored by the planner is never consulted.

4. When the student navigates from the scheduled-lessons UI, the `scheduledSessionId` is
   passed (`scheduled_lessons_section.dart:78`) and received (`tutor_screen.dart:153`), but
   `startLesson` only uses it to flip the session status — never to retrieve pre-generated
   lesson content.

## Student impact

A student schedules a lesson on "Chemical Bonding." During off-periods, the planner
pre-generates a rich lesson with slides, examples, exercises, and homework (using the
student's token budget). When the student taps "Start tutoring," the tutor ignores the
pre-built lesson entirely and generates a brand-new plan from scratch via the LLM. The
off-period prep tokens are wasted, the lesson starts slower, and the student pays for live
generation of content that was already built ahead of time. The token-economy thesis —
"preparation must dominate tokens" — is directly contradicted.

## Steps to reproduce

1. Student schedules a lesson via the planner; `PlannerService.scheduleLesson()`
   pre-generates a lesson and stores `lessonReady: true`, `lessonIds: [<lesson-id>]` on the
   session (`planner_service.dart:628-633`).
2. Student navigates from `scheduled_lessons_section.dart:70-79` (or `daily_plan_card.dart`)
   to the tutor screen, passing `scheduledSessionId: lesson.id` (`tutor_screen.dart:153`).
3. `TutorService.startLesson()` is called (`tutor_service.dart:131`); it loads the session
   at `tutor_service.dart:157-169` but only copies `status`, never reads `lessonReady` or
   `lessonIds`.
4. `startLesson` calls `ConversationManager.generateLessonPlan()` (line 215), which always
   calls `_llmService.chat()` (`conversation_manager.dart:163`) to synthesize a new plan.
5. A new `Lesson` is created from the fresh plan (`tutor_service.dart:230-256`); the
   pre-generated lesson is never looked up or consumed.

## Expected per vision vs Actual in code

- **Expected (Per vision §4.3):** When `startLesson` is called with a `scheduledSessionId`
  and the session has `lessonReady: true` with `lessonIds`, the tutor loads the pre-generated
  `Lesson` blocks from the `LessonRepository` and uses them as the lesson plan. The LLM is
  only invoked live for conversational delivery, adaptive explanation, and answer review — not
  for synthesizing the course from zero. When `lessonReady` is `false` (budget exhausted,
  prep deferred), the tutor falls back to live generation.
- **Actual in code:** `startLesson` (`tutor_service.dart:131-271`) always calls
  `manager.generateLessonPlan()` → `_llmService.chat()` (`conversation_manager.dart:163`),
  generating a fresh plan regardless of whether a pre-generated lesson exists. The
  `LessonRepository` at `tutor_service.dart:57` is available but never consulted for
  pre-generated lesson blocks at start time.

## Code analysis (file:line)

- `lib/core/data/models/session_model.dart:108-109` — `lessonIds` and `lessonReady` fields exist.
- `lib/core/data/models/session_model.dart:205-206` — parsed from JSON.
- `lib/features/planner/services/planner_service.dart:620-633` — `scheduleLesson` stores
  `lessonReady: true`, `lessonIds: [lesson.id]` after pre-generating.
- `lib/features/teaching/services/tutor_service.dart:157-169` — `startLesson` loads scheduled
  session but only copies `status`; never reads `lessonReady` or `lessonIds`.
- `lib/features/teaching/services/tutor_service.dart:215-217` — always calls
  `manager.generateLessonPlan()`.
- `lib/features/teaching/services/conversation_manager.dart:154-198` — `generateLessonPlan()`
  always calls `_llmService.chat()` (line 163); no repository lookup.
- `lib/features/teaching/services/tutor_service.dart:230-256` — creates a new `Lesson` from
  the fresh plan, ignoring any pre-generated lesson.
- `lib/features/lessons/presentation/lesson_list_screen.dart:87` — reads `session.lessonIds`
  for status display but not for content consumption.
- `lib/features/planner/presentation/widgets/scheduled_lessons_section.dart:78` — passes
  `scheduledSessionId` to the tutor screen.

## Solidification criteria

After a lesson is pre-generated by the planner (or by post-lesson prep via
`PreGenerateLessonTool`), `TutorService.startLesson()` checks the scheduled session's
`lessonReady` and `lessonIds`. When `lessonReady` is `true`, it loads the pre-generated
`Lesson` blocks from `LessonRepository` and uses them as the lesson plan — no fresh LLM
call for plan generation. When `lessonReady` is `false`, it falls back to live generation.
A widget test verifies that starting a scheduled lesson with a pre-generated lesson uses the
stored blocks; a service test verifies that the lesson-plan LLM call is skipped when
`lessonReady` is `true`. The prep-vs-live token ratio shifts toward prep after the fix (test
proves the ratio per vision_next_term.md §4.4 acceptance criteria).
