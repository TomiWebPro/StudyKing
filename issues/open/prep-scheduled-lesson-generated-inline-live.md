# Scheduling a lesson generates it inline during the live turn and records its tokens as live `generation`

Status: claimed by sk-vision-solidifier at 2026-11-30T02:17:37Z
## Vision ref

`docs/vision_next_term.md` §0 (Thesis):

> "**Token principle:** preparation of courses must take the **majority of
> tokens**, not live chat. Students must be able to see and steer where
> tokens go."

`docs/vision_next_term.md` §4.1 (Principle):

> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent
> background queue): … Lesson pre-generation (blocks, examples, exercises,
> homework, recap scaffolds) **ahead of each scheduled lesson**."

> "Live tasks stay lean: conversational delivery, adaptive explanation, answer
> review, encouragement — reading pre-built artefacts, not synthesising the
> course from zero."

`docs/vision_next_term.md` §4.2:

> "All prep jobs are visible tasks (`queued → running → done/failed`,
> retry/cancel) — the existing task-manager portal is the UI."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #1):

> "With budgets at defaults, a week of simulated off-periods shows prep tokens >
> live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

## Closeness: DRIFTING

The off-period prep pipeline is otherwise wired end-to-end: `PreGenerateLessonTool`
stamps `feature`/`taskType: 'lesson_prep'`, the `IdleExecutor` gates budget /
quiet-hours / per-subject opt-in, and the task-manager portal shows prep vs live
allocation. But `PlannerService.scheduleLesson` bypasses that pipeline entirely:
it calls `LessonAgentService.generateLesson()` **synchronously** with no
`feature`/`taskType` override, so the call resolves to `lesson_agent` →
`LlmTaskType.generation` (a **live** bucket). Two consequences: the booking turn
blocks on a full lesson-generation LLM call, and the actual lesson-prep tokens
inflate `totalLiveTokens()`, corrupting the §0 prep-vs-live ratio. The closed
`prep-lesson-prep-tokens-misattributed-as-live` fixed only the
`PreGenerateLessonTool` path; the planner scheduling path was left out.

## Severity

Major — every lesson booked through the planner or the mentor `schedule_lesson`
tool (the normal student journey) spends prep tokens during the live turn and
hides them in the live bucket, so the student's lesson-prep budget cap and the
"preparation dominates" claim are both wrong for that work.

## Affected area

- `lib/features/planner/services/planner_service.dart:594-657` — `scheduleLesson`
  awaits `lessonAgentService.generateLesson(...)` inline.
- `lib/features/lessons/services/lesson_agent_service.dart:40-43` — default
  `feature: 'lesson_agent'` resolves to `LlmTaskType.generation`.
- `lib/core/services/llm/model_router.dart:77-83` — `lesson_agent` is grouped
  with live `generation`, not with the prep features.
- `lib/features/planner/providers/planner_providers.dart:23-32` — the provider
  never injects the shared `IdleExecutor`.

## Description

1. Student tells the mentor "book a lesson on Kinematics tomorrow at 5pm" and
   confirms. `ScheduleLessonTool` calls `PlannerService.scheduleLesson`.
2. `scheduleLesson` saves the `Session`, then immediately `await`s
   `LessonAgentService.generateLesson(subjectId, topicId, topicTitle, localeName)`
   with no `feature`/`taskType` override.
3. `LessonAgentService` uses `feature: 'lesson_agent'`; `LlmService._recordCompletion`
   records the actual tokens under `taskType: 'generation'`.
4. `PrepBudgetService.totalLiveTokens()` counts `generation` as live, so the
   student's lesson-prep spend never reaches the `lesson_prep` cap and the
   prep-vs-live bar under-reports preparation.
5. The booking confirmation is delayed by the whole generation call, and no
   `lesson_prep` task ever appears in the task-manager portal.

## Student impact

A student who schedules lessons (the core journey) sees the mentor/planner hang
while the lesson is generated, sees no "preparing lesson" task in the portal, and
sees the live-token share inflated — so they cannot tell that preparation is
happening, cannot steer its budget, and cannot trust the prep-vs-live ratio.

## Steps to reproduce (real student journey)

1. Configure an API key/model.
2. Open the mentor, say "book a Kinematics lesson tomorrow at 5pm", confirm.
3. Observe the reply/booking stall for the duration of lesson generation.
4. Open Settings → LLM Task Manager: no queued `lesson_prep` task is shown; the
   `generation` (live) bucket grew by the lesson-generation tokens and the
   `lesson_prep` counter did not.

## Expected per vision vs Actual in code

- **Expected:** confirming a booking returns promptly; the lesson is prepared as
  a visible `lesson_prep` idle task (queued → running → done/failed) subject to
  budget, quiet hours and per-subject opt-in; its tokens land in the
  `lesson_prep` bucket. If the lesson is not ready by class time, the tutor
  falls back to live generation as it already does for `lessonReady == false`.
- **Actual:** `scheduleLesson` awaits `LessonAgentService.generateLesson` inline,
  records the tokens under live `generation`, and never enqueues a prep task.

## Code analysis (file:line)

- `lib/features/planner/services/planner_service.dart:620-646` — inline
  `generateLesson` with no `feature`/`taskType`; no `IdleExecutor` dependency.
- `lib/features/lessons/services/lesson_agent_service.dart:40-43` — default
  feature `lesson_agent`; `taskType` falls back to `fromFeature`.
- `lib/core/services/llm/model_router.dart:77-83` — `lesson_agent` maps to
  `generation` (live).
- `lib/core/services/prep_budget.dart:255-283` — `totalPrepTokens` /
  `totalLiveTokens` partition by prep-category keys only.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:131-144` —
  the correct prep path exists and already stamps `lesson_prep`.
- `lib/features/teaching/services/tutor_service.dart:361-375, 1062-1080` —
  `startLesson` already falls back to live generation when a scheduled session
  is not `lessonReady`, so deferring prep is safe.

## Solidification criteria

- `PlannerService.scheduleLesson` saves the session with `lessonReady: false`
  and enqueues a `lesson_prep` idle task (feature/taskType `lesson_prep`,
  `requiresHeavy`, subject id, token estimate) instead of generating inline when
  an `IdleExecutor` is wired; the enqueued task links the generated lesson back
  (`lessonIds`, `lessonReady: true`) and notifies lesson-ready.
- The booking call returns without waiting for generation; the task is visible in
  the portal and its tokens are attributed to `lesson_prep`.
- When no `IdleExecutor` is wired (degraded/test path), the inline fallback still
  stamps `feature`/`taskType: 'lesson_prep'` so tokens are never misclassified as
  live.
- Tests prove: no synchronous generation when the executor is wired, one
  `lesson_prep` task enqueued with the right metadata, the task links the lesson
  and marks the session ready, and the inline fallback records `lesson_prep`.
