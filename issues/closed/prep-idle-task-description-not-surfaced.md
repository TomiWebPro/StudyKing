# IdleExecutor drops task description when promoting IdleTask to LlmTask (portal shows "background/background" instead of human-readable labels)

Status: claimed by vision-solidifier at 2026-10-21T11:05:57Z (took over from vision-solidifier, stale)
- **Vision ref:** `docs/vision_next_term.md` §4.2: "All prep jobs are visible
  tasks (queued → running → done/failed, retry/cancel)" and "Students must be
  able to see and steer where tokens go." §0 token principle: "Students must be
  able to see and steer where tokens go." §4.1: prep jobs include "Mastery/plan
  refresh (weak-topic analysis, readiness scoring, roadmap adjustment proposals)"
  — these are the "Post-lesson adherence update" style tasks whose descriptions
  are lost.

## Closeness: FRAGILE (deviation in task transparency)

The prep *machinery* is fully built: `IdleExecutor` owns the off-period queue
(`IdleTask` list with human-readable `description` field, line 28/75), applies
quiet-hours / CPU-battery / per-subject / budget gates (line 419-485), promotes
each task to an `LlmTask` via `LlmTaskManager.createTask` (line 506-517), and
the `LlmTaskManagerScreen` portal displays `task.feature` as the title and
`task.taskType` as the subtitle (line 572, 577-583). The `LlmTask` model
itself has a `description` field (`llm_task_manager.dart:20,44`) and
`createTask` accepts a `description` parameter (`llm_task_manager.dart:185`).

However, when the `IdleExecutor` promotes an `IdleTask` to an `LlmTask` at
`idle_executor.dart:510-516`, it **does not pass** `description: next.description`.
The call only passes `feature`, `modelId`, and `taskType`:
```dart
final taskId = manager?.createTask(
        feature: next.feature ?? 'idle_executor',
        modelId: 'background',
        taskType: next.taskType ?? LlmTaskType.background.name,
      ) ??
      '';
```
The `IdleTask.description` (e.g., "Post-lesson adherence update", "Pre-generate
lesson for Organic Chemistry Chapter 3", "Refresh mastery for Biology Unit 2")
is therefore dropped at creation time. In the portal, the student sees the
`task.feature` (e.g., "idle_executor", "lesson_prep") and
`task.taskType` ("background") as the only labels — a generic
"background/background" or "idle_executor/background" pair, with no
human-readable description of what the task actually does. This breaks the §0
mandate that students "see and steer where tokens go" — they can see *that* a
background task is running, but not *what* it is or *for what purpose*.

## Severity

`MAJOR` — the vision's §0 token-principle explicitly requires that "Students
must be able to see and steer where tokens go," and §4.2 requires prep jobs to be
"visible tasks" with clear status. A task showing "background/background" tells
the student nothing about whether this is prep for lessons, mastery refresh,
question variants, or PDF ingestion — defeating the transparency purpose.

## Affected area

`lib/core/services/llm_agent/idle_executor.dart:510-516` — `createTask` call
omits `description: next.description`.
`lib/core/services/llm_task_manager.dart:182-205` — `createTask` accepts
`description` but `IdleExecutor` never passes it.
`lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:560-598` —
portal displays `task.feature` and `task.taskType` but not
`task.description` even if it were populated.

## Description

The `IdleTask` model carries a required `description` field
(`idle_executor.dart:28,75`) that is set at enqueue time
(`enqueue` line 349, `enqueuePrepTool` line 378) and persisted to Hive
(`toPersistJson` line 96). When the executor begins running a task, it creates
a parent `LlmTask` on `LlmTaskManager` so the task portal can track token spend
(`idle_executor.dart:510-517`). The `LlmTask` model has a `description` field
(`llm_task_manager.dart:20`) and `createTask` accepts a `description` parameter
(`llm_task_manager.dart:185`) — but the `createTask` call at
`idle_executor.dart:510-516` does NOT pass `description: next.description`. The
description is silently lost. Even if the `LlmTaskManagerScreen` were updated
to display `task.description` (it currently doesn't — it shows `task.feature`
as the title and `task.taskType` as the subtitle at line 572, 577-583), the
description would still be `null` on the `LlmTask` because it was never passed.

Note: `PreGenerateLessonTool.execute()` (`pre_generate_lesson_tool.dart:118-123`)
also creates its own internal `LlmTask` without `description`, but that task
tracks internal tool execution tokens — the primary customer-facing gap is the
IdleExecutor's parent task, which is the one the student sees in the portal as a
top-level entry labeled "background/background".

## Student impact

A student opens the LLM Task Manager portal (the §4.2 "student-steered
budgets" transparency UI) and sees a task titled "idle_executor" with subtitle
"Type: background". They cannot tell whether this is (a) pre-generating lesson
blocks for tomorrow's chemistry class, (b) refreshing mastery scores, or (c)
generating question variants. They cannot judge what purpose the
currently-running off-period work serves, so they cannot meaningfully "steer"
it (pause, retry, or reprioritize) — directly contradicting the §0 token
principle. If the description were propagated and displayed, the student would
see "Post-lesson adherence update" or "Pre-generate lesson: Organic Chemistry
Chapter 3" — immediately actionable context.

## Steps to reproduce (student journey)

1. Student enables "Prepare while I'm away" (§4.2) and triggers an off-period
   prep task (e.g., the mentor schedules lesson pre-generation overnight).
2. Student opens the LLM Task Manager portal (`LlmTaskManagerScreen`).
3. The portal shows a task with title "idle_executor" (or "lesson_prep") and
   subtitle "Type: background" — no human-readable description of what the task
   does or which topic it is preparing.
4. Student cannot tell what purpose the running task serves.

## Expected per vision vs Actual in code

- **Expected (§0 + §4.2):** the task portal shows human-readable task
  descriptions (e.g., "Post-lesson adherence update", "Pre-generate lesson:
  Biology Unit 2") so students "see and steer where tokens go." The
  `IdleTask.description` is propagated to the `LlmTask.description` and
  surfaced in the portal.
- **Actual:** `idle_executor.dart:510-516` calls `createTask` without
  `description: next.description`; `llm_task_manager_screen.dart:560-598` does
  not render `task.description` even if populated.

## Code analysis

- `lib/core/services/llm_agent/idle_executor.dart:28,75` — `IdleTask` has
  required `description` field.
- `lib/core/services/llm_agent/idle_executor.dart:349,378` — `description` is
  set at enqueue time (e.g., "Pre-generate lesson for Organic Chemistry
  Chapter 3", "Post-lesson adherence update").
- `lib/core/services/llm_agent/idle_executor.dart:510-516` — `createTask` call
  passes `feature`, `modelId`, `taskType` but NOT `description: next.description`.
- `lib/core/services/llm_task_manager.dart:20,44,185,195` — `LlmTask` model has
  `description` field; `createTask` accepts and stores it.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:571-583` —
  portal renders `task.feature` (title) and `task.taskType` (subtitle) but not
  `task.description`.
- `test/core/services/llm_agent/idle_executor_test.dart` — no assertion on
  `createTask` receiving the `IdleTask.description`.

## Solidification criteria (student-facing "done")

1. `idle_executor.dart:510-516`: pass `description: next.description` in the
   `createTask` call so the `LlmTask` carries the human-readable label.
2. `llm_task_manager_screen.dart:560-598`: render `task.description` in the
   task list item (e.g., as a subtitle below `task.feature`, or as a tooltip
   on the feature label) — falling back to `task.taskType` only when
   `description` is null (for legacy tasks).
3. A test asserting: when `IdleExecutor` promotes an `IdleTask` with
   `description: "Post-lesson adherence update"` to an `LlmTask`, the
  `LlmTask.description` equals that string (use a fake `LlmTaskManager` or
  spy on `createTask` arguments).
4. A test (or widget test on `LlmTaskManagerScreen`) asserting the portal
   displays the human-readable description, not just `task.taskType`.
