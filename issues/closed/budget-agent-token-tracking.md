# AgentLoop completes tasks without tokensUsed; LlmTask lacks taskType — token/task transparency broken for agent-driven tasks
Status: claimed by sk-budget-solidifier at 2026-10-16T00:28:25Z
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

`docs/vision_next_term.md` §4.2:
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel) —
> the existing task-manager portal is the UI, extended with category filters and
> budget bars."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #3):
> "Heavy prep defers under simulated CPU pressure (fake monitor → scheduler test)."

## Closeness: MISSING

The `LlmTask` model (`llm_task_manager.dart:10-93`) carries a `tokensUsed` field and an
`estimatedCost` field, but has **no `taskType` field** — so the task manager portal
cannot categorise or filter tasks by purpose. More critically, `AgentLoop` — the
think→act→observe controller that drives every mentor/assistant interaction — completes
its `LlmTask` with a bare `_taskManager?.completeTask(taskId)` call at
`agent_loop.dart:137`, never passing `tokensUsed` or `estimatedCost`. The
`completeTask` signature defaults both to 0 (`llm_task_manager.dart:192`), so every
agent-driven task permanently shows **zero tokens** in `LlmTaskManagerScreen`.

The LLM usage *is* recorded in `LlmUsageMeter` (via `llm_chat_service.dart:534-541`), but
that data lives in a separate sink and is never fed back into the `LlmTask` record. The
task portal (`LlmTaskManagerScreen`) shows `task.tokensUsed > 0` (line 457) as the gate for
displaying token data — and since `AgentLoop` always passes 0, the token column is never
shown for any agent-driven task.

The `IdleExecutor` has the same defect (`idle_executor.dart:109`:
`_llmTaskManager?.completeTask(taskId)` without tokensUsed). The `IngestPdfToKbTool`
and other `PrepTool` subclasses also call `completeTask(taskId)` without tokensUsed
(`ingest_pdf_to_kb_tool.dart:119`). Only direct LLM-service callers that manually pass
token estimates populate this field.

We are not getting closer — the `LlmTask` model has never gained a `taskType` field,
and the primary completion sites (`AgentLoop`, `IdleExecutor`, prep tools) all drop
token data on completion.

## Severity

Major — the "task manager portal to view actively running inferencing task and for what
purpose" is the student-facing surface for token/task transparency (vision §4.2 §4.4,
agent_must_read §102). It cannot show what purpose an agent task served (no taskType) nor
how many tokens it consumed (tokensUsed = 0). The prep-budget live counters and
category filters (vision §4.2) cannot function because the underlying task records carry
no category and no token count.

## Affected area

- `lib/core/services/llm_agent/agent_loop.dart:41` — creates task via
  `_taskManager?.createTask(feature: feature, modelId: _modelId)`.
- `lib/core/services/llm_agent/agent_loop.dart:137` —
  `_taskManager?.completeTask(taskId)` with no `tokensUsed`, no `estimatedCost`.
- `lib/core/services/llm_task_manager.dart:10-35` — `LlmTask` model has `tokensUsed`
  (line 17, defaults to 0) and `estimatedCost` (line 18) but **no `taskType` field**.
- `lib/core/services/llm_task_manager.dart:192-203` — `completeTask(taskId,
  {tokensUsed = 0, estimatedCost = 0.0})` — defaults silently zero out token data.
- `lib/core/services/llm_agent/idle_executor.dart:109` —
  `_llmTaskManager?.completeTask(taskId)` without tokensUsed.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:119` —
  `_taskManager?.completeTask(taskId)` without tokensUsed.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:98` —
  `hasTokenData = tasks.any((t) => t.tokensUsed > 0)` — always false for agent-driven tasks.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:457` —
  `if (task.tokensUsed > 0)` gate never renders for AgentLoop tasks.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:129-143` — task list
  `ListView.builder` has no task-type/category filter (vision §4.2: "extended with
  category filters").

## Student impact

A student opens the LLM Task Manager expecting to see "Mentor — 2.4K tokens spent" or
"Lesson prep — 12K tokens." Instead they see all tasks with 0 tokens and no category
labels. They cannot tell which tasks consumed their API budget, cannot filter to "show me
only background prep," and the live budget bars in the same screen read zero for every
prep category because the underlying `LlmTask` records carry no `taskType`.

## Steps to reproduce (real student journey)

1. Student configures an API key and asks the mentor: "What are my weak topics?"
2. The mentor calls `GetWeakTopicsTool` via `AgentLoop.run()`.
3. `AgentLoop` creates a task (`agent_loop.dart:41`) and completes it
   (`agent_loop.dart:137`) without passing `tokensUsed`.
4. Student opens Settings → LLM Task Manager.
5. Observe: the task shows "0 tokens" (or no token row at all, since
   `hasTokenData` is false) and has no category/task-type label. There is no filter
   dropdown to show "only mentor tasks" or "only background tasks."

## Expected per vision vs Actual

- **Expected:** Each `LlmTask` records its `taskType` (e.g. `mentor`, `tutor`,
  `pdf_ingestion`) and `tokensUsed`/`estimatedCost` on completion. `LlmTaskManagerScreen`
  shows per-task tokens, a task-type filter dropdown, and live budget bars keyed to the
  same categories.
- **Actual:** `LlmTask` has no `taskType` field (`llm_task_manager.dart:10-35`).
  `AgentLoop.completeTask` and `IdleExecutor` call `completeTask(taskId)` without
  `tokensUsed`, so every task shows 0 tokens (`llm_task_manager.dart:192` defaults to 0).
  The screen has no task-type filter (`llm_task_manager_screen.dart:129-143`).

## Code analysis

- `lib/core/services/llm_agent/agent_loop.dart:41` —
  `final taskId = _taskManager?.createTask(feature: feature, modelId: _modelId) ?? '';`
- `lib/core/services/llm_agent/agent_loop.dart:137` —
  `_taskManager?.completeTask(taskId);`  ← tokensUsed defaults to 0.
- `lib/core/services/llm_task_manager.dart:10-35` — `LlmTask` fields: `id`, `feature`,
  `modelId`, `status`, `startTime`, `endTime`, `tokensUsed` (default 0), `estimatedCost`
  (default 0.0), `error`, `description`, `cancelCompleter`. **No `taskType` field.**
- `lib/core/services/llm_task_manager.dart:192-203` — `completeTask` signature:
  `void completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0})`.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:98` —
  `final hasTokenData = tasks.any((t) => t.tokensUsed > 0);`.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:129-143` —
  task list with no filter widget.
- `lib/core/services/llm_usage_meter.dart:534-541` — the LLM service records usage
  (`_usageMeter?.recordUsage(..., taskType: LlmTaskType.fromFeature(feature)?.name)`)
  but this data is never passed back to `LlmTaskManager.completeTask`.

## Solidification criteria

A student asks the mentor a question. After the turn, the `LlmTaskManagerScreen` shows the
task with its actual token count (e.g. "Mentor — 1.2K input, 800 output") and a task-type
label. The student can filter the task list by type (e.g. "Show only mentor tasks" or
"Show only background prep"). A unit test on `AgentLoop` asserts that after `run()`
completes, the finished `LlmTask` has `tokensUsed > 0` and a populated `taskType`.
