# IdleExecutor completes background tasks without tokensUsed — task portal shows 0 tokens for all prep/agent tasks

Status: claimed by sk-vision-solidifier at 2026-10-17T04:13:19Z (took over from sk-prep-heavy, stale)
## Vision ref

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel)
> — the existing task-manager portal is the UI, extended with category filters and
> budget bars. Reuse `IdleTask`/`LlmTask` types; do not invent a parallel tracker."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #2):
> "Student can halve PDF-parsing spend and see variant/plan prep continue
> within caps (widget test on settings + service test on enforcement)."

## Closeness: FRAGILE

The `LlmTask` model now has a `taskType` field (`llm_task_manager.dart:26`) and
`AgentLoop.run()` / `runStream()` were fixed to aggregate per-call token counts
from the LLM service and pass them to `completeTask`
(`agent_loop.dart:150-167`, `agent_loop.dart:351-368`). The `LlmService` records
usage correctly via `_recordCompletion` (`llm_chat_service.dart:520-541`). The
`LlmTaskManagerScreen` has a `hasTokenData` gate and per-task token display
(`llm_task_manager_screen.dart:99`, `:457`).

However, `IdleExecutor._tryExecuteNext()` — the off-period queue that runs the
majority of prep work — still calls `_llmTaskManager?.completeTask(taskId)` with
**no `tokensUsed` or `estimatedCost`** (`idle_executor.dart:169`), defaulting
both to 0 (`llm_task_manager.dart:192-203`). This was previously tracked in the
closed issue `budget-agent-token-tracking.md`, which described the same defect
across `AgentLoop`, `IdleExecutor`, and prep tools. The `AgentLoop` path was
subsequently fixed (see `agent_loop.dart:163-167`), but the `IdleExecutor` path
was never updated.

The consequence is structural: `IdleExecutor` wraps arbitrary closures
(`IdleTask.taskFn`) that may or may not call the LLM service directly. When a
prep task does invoke the LLM service (e.g. via `PreGenerateLessonTool.execute()`
which calls `LessonAgentService.generateLesson()` → `LlmService.chatStream`),
the LLM service records its own per-call task in `LlmTaskManager` with correct
tokens. But the **outer** `IdleExecutor`-created `LlmTask` (the one the student
sees in the task-manager portal, categorized under its prep category) is completed
with `tokensUsed: 0`. The task the student clicks on shows "0 tokens" even though
the aggregated per-call tasks consumed thousands. This makes `hasTokenData`
unreliable, breaks the "halve PDF-parsing spend" acceptance criterion (the
student cannot see per-task token spend to verify caps), and renders the
task-type filter's budget-bar integration meaningless for idle/prep work.

We are getting closer on the agent side but devolving on the idle/prep side —
the fix applied to `AgentLoop` was not ported to `IdleExecutor`.

## Severity

Major — the task-manager portal (vision §4.2: "All prep jobs are visible tasks")
cannot display accurate token spend for prep tasks. The primary off-period queue
completes every task with `tokensUsed: 0`, making the student-facing token
transparency surface unreliable for the category of work (prep) that dominates
the token economy (vision §0: "preparation of courses must take the majority of
tokens").

## Affected area

- `lib/core/services/llm_agent/idle_executor.dart:165-169` — the task execution
  block:
  ```dart
  try {
    await _executeTask(next);
    next.isCompleted = true;
    if (taskId.isNotEmpty) _llmTaskManager?.completeTask(taskId);  // ← no tokensUsed
  } catch (e) {
  ```
  `completeTask` defaults `tokensUsed = 0` and `estimatedCost = 0.0`
  (`llm_task_manager.dart:192-203`).
- `lib/core/services/llm_llm_task_manager.dart:192-203` — `completeTask` signature:
  ```dart
  void completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0})
  ```
  Silent zero defaults swallow all token data from `IdleExecutor` callers.
- `lib/core/services/llm_agent/agent_loop.dart:163-167` — `AgentLoop.run()` was
  fixed to aggregate tokens:
  ```dart
  _taskManager?.completeTask(taskId, tokensUsed: totalTokens, estimatedCost: totalCost);
  ```
  but `IdleExecutor` was never updated to follow the same pattern.
- `lib/core/services/llm_agent/agent_loop.dart:364-368` — `runStream()` likewise
  aggregates and passes `tokensUsed`.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:99` —
  `hasTokenData = tasks.any((t) => t.tokensUsed > 0)` is false when all visible
  tasks are `IdleExecutor`-created prep tasks (they show 0), causing the screen
  to skip the token-usage display panel.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:457` —
  `if (task.tokensUsed > 0)` gate never renders the token row for IdleExecutor
  tasks.
- `lib/core/services/llm_task_manager.dart:10-41` — `LlmTask` has `tokensUsed`
  (default 0) and `taskType` (nullable) fields; the model supports the data
  but `IdleExecutor` never populates it.

## Student impact

A student opens Settings → LLM Task Manager after an overnight prep cycle. The
task list shows five completed `background` and `pdf_ingestion` tasks, each
displaying "0 tokens." The budget bars read zero for every category even though
the student's API provider shows thousands of tokens consumed. The student
cannot tell which prep task consumed the most tokens, cannot verify that halving
the PDF→KB cap actually reduced ingestion spend (acceptance criterion §4.4 #2
fails), and the `hasTokenData` gate hides the token-usage panel entirely.

## Steps to reproduce (real student journey)

1. Student configures an API key and model, then completes a lesson.
2. `TutorService.endLesson()` enqueues post-lesson prep via
  `LlmAgent.enqueueBackgroundTask` (`tutor_service.dart:450,463,476`), which
  delegates to `IdleExecutor.enqueue` (`idle_executor.dart:73-90`).
3. `IdleExecutor._tryExecuteNext()` creates an `LlmTask` via
  `LlmTaskManager.createTask(...)` (`idle_executor.dart:158-163`) and executes
  the task (which internally calls the LLM service, recording per-call usage).
4. On completion, line 169 calls `_llmTaskManager?.completeTask(taskId)` with no
  `tokensUsed`.
5. Student opens `LlmTaskManagerScreen`. Each task row shows "0 tokens."
  `hasTokenData` is false (no `IdleExecutor`-created task ever has `tokensUsed > 0`),
  so the token-usage panel is hidden.

## Expected per vision vs Actual

- **Expected:** `IdleExecutor._tryExecuteNext()` aggregates token counts from
  any per-call `LlmTask` records created during task execution (mirroring the
  `AgentLoop` pattern at `agent_loop.dart:150-167`) and passes
  `tokensUsed` and `estimatedCost` to `completeTask`. The task-manager portal
  shows real per-task token counts for prep work, and `hasTokenData` is true when
  any completed task consumed tokens.
- **Actual:** `IdleExecutor` calls `completeTask(taskId)` with no arguments;
  every idle/prep task shows `tokensUsed: 0`. The per-call tasks created by the
  LLM service exist in `LlmTaskManager` but are not attributed to the
  parent `IdleExecutor` task the student sees in the portal.

## Code analysis

- `lib/core/services/llm_agent/idle_executor.dart:155-178`:
  ```dart
  _isExecuting = true;
  next.isRunning = true;

  final taskId = _llmTaskManager?.createTask(
        feature: next.feature ?? 'idle_executor',
        modelId: 'background',
        taskType: next.taskType ?? LlmTaskType.background.name,
  ) ?? '';
  if (taskId.isNotEmpty) _llmTaskManager?.startTask(taskId);

  try {
    await _executeTask(next);
    next.isCompleted = true;
    if (taskId.isNotEmpty) _llmTaskManager?.completeTask(taskId);  // ← no tokensUsed
  } catch (e) {
  ```
- `lib/core/services/llm_agent/idle_executor.dart:181-185`:
  `_executeTask(task)` simply calls `await task.taskFn!()` — the task function
  may invoke `LlmService.chatStream/chat`, which creates its own per-call
  `LlmTask` with correct tokens via `_recordCompletion`
  (`llm_chat_service.dart:671-677`), but those records are siblings of the
  `IdleExecutor`-created task, never aggregated onto it.
- `lib/core/services/llm_agent/agent_loop.dart:150-167` — the working template:
  ```dart
  var totalTokens = 0;
  var totalCost = 0.0;
  if (_taskManager != null) {
    for (final t in _taskManager!.tasks) {
      if (preRunTaskIds.contains(t.id) || t.id == taskId) continue;
      totalTokens += t.tokensUsed;
      totalCost += t.estimatedCost;
    }
  }
  _taskManager?.completeTask(taskId, tokensUsed: totalTokens, estimatedCost: totalCost);
  ```
  `IdleExecutor` has no equivalent aggregation.
- `lib/core/services/llm_task_manager.dart:192-203` — `completeTask` defaults
  `tokensUsed = 0`, `estimatedCost = 0.0`; no caller-side warning when omitted.
- `lib/core/services/llm_task_manager.dart:10-35` — `LlmTask` fields:
  `tokensUsed` (default 0, line 35), `taskType` (nullable, line 40).

## Solidification criteria

A student completes a lesson and opens Settings → LLM Task Manager. Each
post-lesson prep task in the task list shows a non-zero token count (e.g.
"12.4K tokens") in its row, and the `hasTokenData` gate is true so the
token-usage panel is visible. The aggregate prep-category totals in the budget
bars reflect real spend.

Concretely:
1. `IdleExecutor._tryExecuteNext()` snapshots existing task IDs before executing
  the task (mirroring `preRunTaskIds` in `AgentLoop`), executes the task, then
  aggregates `tokensUsed` and `estimatedCost` from any `LlmTask` records created
  during execution that were not in the pre-snapshot.
2. It passes `tokensUsed` and `estimatedCost` to `completeTask`.
3. A unit test on `IdleExecutor` creates a fake `LlmTaskManager` with a fake
  `LlmService` that creates a per-call task with `tokensUsed: 1500`, enqueues an
  `IdleTask` whose `taskFn` calls the service, calls `processNext()`, and asserts
  the `IdleExecutor`-created `LlmTask` has `tokensUsed >= 1500` after completion.
4. A widget test on `LlmTaskManagerScreen` seeded with an `IdleExecutor`-created
  task that has `tokensUsed > 0` shows the token row and the `hasTokenData` panel.
