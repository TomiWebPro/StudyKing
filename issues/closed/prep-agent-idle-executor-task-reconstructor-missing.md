# Agent's IdleExecutor never calls setTaskReconstructor — post-lesson prep tasks restored from the idle_tasks box are silently drained as no-ops

Status: claimed by sk-solidifier at 2026-10-20T14:42:37Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue):
> … Lesson pre-generation (blocks, examples, exercises, homework, recap) ahead of each scheduled lesson.
> … Mastery/plan refresh (weak-topic analysis, readiness scoring, roadmap adjustment proposals — never silent commits)."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel) —
> the existing task-manager portal is the UI, extended with category filters and budget bars.
> Reuse `IdleTask`/`LlmTask` types; do not invent a parallel tracker."

`docs/vision_next_term.md` §4.4 acceptance #1:
> "With budgets at defaults, a week of simulated off-periods shows prep tokens
> > live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

## Closeness

DRIFTING → FRAGILE — the `IdleExecutor` persistence infrastructure (Hive box, `init()`, `_loadFromBox`/`_persist`) and the budget/CPU/quiet-hours/per-subject gates are all in place for the IngestionProvider's path: `BulkIngestionService.init()` opens the box, loads jobs, and calls `_registerTaskReconstructor()` (which calls `_idleExecutor.setTaskReconstructor(...)`). The post-lesson prep path wired in `AgentFactory.create()` calls `startIdleMonitoring()` but never `init()` (covered by the separate open issue `agent-factory-idle-executor-not-initialized.md`) AND, critically, **never calls `setTaskReconstructor`**. 

Even after `init()` is fixed for the agent's `IdleExecutor`, tasks restored from the `idle_tasks` Hive box arrive with `taskFn == null` (closures cannot be serialized). Without a `TaskReconstructor`, `_tryExecuteNext()` at `idle_executor.dart:448-460` silently drains them as no-ops (logged at `d` level, marked `isCompleted = true`), never executing the adherence check, weak-topic reanalysis, or next-topic lesson pre-generation. The IngestionProvider's task reconstructor only handles `pdf_ingestion` tasks (`bulk_ingestion_service.dart:330`); the agent's prep tasks (`lesson_prep`, `background`) are unhandled by any registered reconstructor.

The result: fixing the `init()` issue alone makes the tasks *visible* in the queue but they remain *unexecutable* — the §4.2 promise that "the polling timer resumes and executes them" is silently broken.

## Severity

Major — silently defeats the core "prepare while I'm away" promise for every post-lesson prep task. `TutorService.endLesson()` → `_enqueueBackgroundTasks` → `LlmAgent.enqueuePrepTask` enqueues three prep tasks on the agent's `IdleExecutor` (post-lesson adherence update, weak-topic reanalysis, next-topic lesson pre-generation). Once `init()` is called, these persist to the `idle_tasks` Hive box. On relaunch, `init()` restores them — but with `taskFn == null` and no `TaskReconstructor` registered, `_tryExecuteNext` drains each as a no-op, marking them `isCompleted = true` without executing them. The student sees a green "done" status for prep work that never ran; adherence numbers are stale, weak-topic analysis is stale, and the next lesson is never pre-built. The §0 thesis ("preparation dominates tokens") is silently false for the post-lesson cohort.

## Affected area

- `lib/core/services/llm_agent/llm_agent.dart:147-156` — `AgentFactory.create()` constructs an `IdleExecutor` and calls `startIdleMonitoring()` (line 156) but **never calls `idleExecutor.setTaskReconstructor(...)`**.
- `lib/core/providers/llm_agent_providers.dart:326-360` — `llmAgentProvider` family calls `AgentFactory.create(...)` (line 347) and never registers a task reconstructor on the resulting executor.
- `lib/core/services/llm_agent/idle_executor.dart:448-460` — when `next.taskFn == null` (always true for restored tasks) and `_taskReconstructor?.call(next)` returns `null` (because no reconstructor is registered), the task is drained as a no-op: `isCompleted = true`, `_persist()`, `_notify()`, `return`.
- `lib/core/services/llm_agent/idle_executor.dart:221-223` — `setTaskReconstructor` exists and is documented as the mechanism for "re-attaching" a closure; it is the only method that can make a restored task executable.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:276,328-329` — the IngestionProvider's `BulkIngestionService.init()` calls `executor.setTaskReconstructor(...)` but only handles `pdf_ingestion` task types (returns `null` for all others at line 330).
- `lib/features/teaching/services/tutor_service.dart:521-538` — `_enqueueAdherenceCheck` creates an `IdleTask` with `feature: PrepCategory.background.taskTypeKey`, `taskType: PrepCategory.background.taskTypeKey`. This task is inseparable from a closure capturing `_planOrchestrator` — unserializable.
- `lib/features/teaching/services/tutor_service.dart:541-557` — `_enqueueWeakTopicAnalysis` creates an `IdleTask` with `feature: PrepCategory.background.taskTypeKey`. Closure captures `_masteryService`.
- `lib/features/teaching/services/tutor_service.dart:647-661` — `_enqueueNextTopicPrep` creates an `IdleTask` with `feature: PrepCategory.lessonPrep.taskTypeKey`, `subjectId: session.subjectId`. Closure captures `this` (the `TutorService`) and calls `_preGenerateLessonTool.execute(...)`.

Contrast with the correctly-wired IngestionProvider path:
- `lib/features/ingestion/providers/ingestion_providers.dart:163-182` — `idleExecutorProvider` calls `executor.init()` (line 179) and the downstream `bulkIngestionServiceProvider` calls `service.init()` (line 195) which calls `_registerTaskReconstructor()` (line 276) → `setTaskReconstructor` (line 329).
- `lib/features/ingestion/services/bulk_ingestion_service.dart:328-349` — the reconstructor looks up the task's `jobId` in the restored `_jobs` list and rebuilds a `_processJob(job)` closure.

## Description

The `IdleExecutor` was given full Hive persistence to honor Vision Next-Term §4.2's "Prepare while I'm away" surviving app termination. The persistence layer — the `idle_tasks` Hive box, `IdleTask.toPersistJson`/`fromPersistJson` serializers, the `_loadFromBox`/`_saveToBox`/`_persist` methods — all exist and are wired for the **IngestionProvider's** `IdleExecutor`.

However, `AgentFactory.create()` — which constructs the `IdleExecutor` used by the mentor agent (`LlmAgent`) and by `TutorService` for post-lesson prep — calls `startIdleMonitoring()` but **never calls `setTaskReconstructor`**.

The consequence flows from `IdleExecutor._tryExecuteNext()` (`idle_executor.dart:368`):

1. On app relaunch, `init()` (once called) opens the `idle_tasks` box and restores queued `IdleTask` objects via `_loadFromBox()`. Each restored task has `taskFn == null` because functions cannot be serialized to Hive.
2. `_tryExecuteNext` reaches the closure-reconstruction block at `idle_executor.dart:448`: `if (next.taskFn == null)` → yes.
3. `final closure = _taskReconstructor?.call(next);` → `_taskReconstructor` is `null` for the agent's executor (never set), so `closure` is `null`.
4. At `idle_executor.dart:450-459`: `if (closure == null)` → yes → the task is marked `isCompleted = true`, persisted, and returned. **The task is silently drained as a no-op.**
5. The next poll finds the next restored task, repeats — all post-lesson prep tasks are marked "done" without ever running.

The IngestionProvider demonstrates the correct pattern: `BulkIngestionService.init()` calls `_registerTaskReconstructor()`, which registers a closure that looks up the `jobId` in the restored `_jobs` list and rebuilds a `_processJob(job)` closure (only for `pdf_ingestion` tasks). The agent's path has no equivalent — no service registers a `TaskReconstructor` that can rebuild closures for `lesson_prep` or `background` tasks.

A subtlety: the IngestionProvider's `IdleExecutor` and the agent's `IdleExecutor` are **separate instances**. The agent's executor is constructed in `AgentFactory.create()` (`llm_agent.dart:147-155`); the ingestion executor is constructed in `ingestion_providers.dart:163-182`. They do not share a task reconstructor. So even though the IngestionProvider's reconstructor exists, it cannot rescue the agent's prep tasks — it returns `null` for non-`pdf_ingestion` task types.

This is NOT subsumed by `agent-factory-idle-executor-not-initialized.md` (open), which is about `init()` never being called. That issue ensures tasks persist to the box; this issue ensures restored tasks can **execute**. Both must be fixed for the §4.2 promise to hold.

## Student impact

A student completes a 30-minute tutoring lesson on "Stoichiometry" and ends it. `TutorService.endLesson()` enqueues three prep tasks onto the agent's `IdleExecutor`: (a) post-lesson adherence check, (b) weak-topic reanalysis, (c) next-topic lesson pre-generation. The student puts the app in their pocket. The OS terminates the process.

When the student opens the app the next morning:

- If `init()` is fixed but the task reconstructor is not (the scenario this issue describes): `init()` opens the `idle_tasks` box, restores the three tasks, and the polling timer resumes. But `_tryExecuteNext` finds each task with `taskFn == null` and no reconstructor → each is silently marked `isCompleted = true` and drained as a no-op.
- The `LlmTaskManagerScreen` shows three tasks under their respective categories (`background`, `lesson_prep`) with status `done` — but **no tokens were consumed** because the closures never ran.
- The next lesson was never pre-built — the lesson list for the weak topic is empty.
- Adherence numbers are stale.
- Weak-topic analysis is stale.
- The §4.2 "prep tokens > live tokens" counter looks healthy (other prep paths still run), masking the failure.

The student has no signal that the post-lesson prep was silently skipped. The §0/§4.1 thesis ("preparation dominates tokens, prep is pre-built ahead of lessons") is silently false for every lesson that was ended and backgrounded.

## Steps to reproduce (real student journey)

1. Student enables "Prepare while I'm away" + quiet-hours in Settings → Preparation budget.
2. Student starts and completes a tutoring lesson on "Newton's Laws" (8 LLM turns).
3. Student ends the lesson (`TutorService.endLesson`, `tutor_service.dart:352`). `endLesson` calls `_enqueueBackgroundTasks` (line 367), which calls `_llmAgent.enqueuePrepTask(...)` three times (lines 522, 542, 649) → `IdleExecutor.enqueuePrepTool` → adds three `IdleTask`s to `_queue` with closures, `feature`/`taskType` set to `background`/`lesson_prep`.
4. On the next app launch (after `init()` is fixed): `init()` opens `idle_tasks` box, `_loadFromBox()` restores the three `IdleTask`s (with `taskFn == null`).
5. `_tryExecuteNext()` reaches line 448: `next.taskFn == null` → yes. Line 449: `_taskReconstructor?.call(next)` → `_taskReconstructor` is `null` (never set by `AgentFactory.create()`). Line 450: `closure == null` → yes. Lines 456-459: `next.isCompleted = true; _persist(); _notify(); return;` — task drained as no-op.
6. Observe: the `LlmTaskManagerScreen` shows three tasks with status `done` and `tokensUsed = 0`. The next lesson was never pre-built; adherence is stale; weak-topic reanalysis never ran.

## Expected per vision vs Actual in code

- **Expected (§4.1/§4.2):** Prep tasks enqueued by the mentor agent's `IdleExecutor` survive app termination AND resume execution on the next app launch. `setTaskReconstructor` is called (by `AgentFactory.create()` or by a provider-level wiring) with a closure that, given a restored `IdleTask`'s `feature`/`taskType`/`jobId`/`payload`, rebuilds the executable closure using services available in the process (e.g., `PlannerOrchestrator.checkAdherence`, `MasteryGraphService.getWeakTopics`, `PreGenerateLessonTool.execute`).
- **Actual:** `AgentFactory.create()` (`llm_agent.dart:147-156`) creates the `IdleExecutor` and calls `startIdleMonitoring()` (line 156) but never calls `setTaskReconstructor`. The `llmAgentProvider` (`llm_agent_providers.dart:347`) also never calls it. The `idle_tasks` box may hold the tasks (after `init()` is called), but `_tryExecuteNext` (`idle_executor.dart:448-460`) drains restored tasks as no-ops because `_taskReconstructor` is `null` and returns `null` for the agent's `lesson_prep`/`background` task types.

## Code analysis (file:line)

- `lib/core/services/llm_agent/llm_agent.dart:147-156` — `AgentFactory.create()` constructs `IdleExecutor(...)` then calls `idleExecutor.startIdleMonitoring()` (line 156). **No `idleExecutor.setTaskReconstructor(...)` call.**
- `lib/core/providers/llm_agent_providers.dart:326-360` — `llmAgentProvider` family calls `AgentFactory.create(...)` (line 347); **no `setTaskReconstructor` call** anywhere in the provider or its consumers (`tutor_screen.dart:115`, `mentor_providers.dart:84`).
- `lib/core/services/llm_agent/idle_executor.dart:221-223` — `setTaskReconstructor` exists, documented as the mechanism for re-attaching closures to restored tasks.
- `lib/core/services/llm_agent/idle_executor.dart:448-460` — the drain-as-no-op path: when `taskFn == null` and `_taskReconstructor?.call(next)` returns `null`, the task is marked `isCompleted = true` without executing.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:276` — `BulkIngestionService.init()` calls `_registerTaskReconstructor()` after loading jobs from the box.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:328-329` — `_registerTaskReconstructor` calls `_idleExecutor.setTaskReconstructor(...)`.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:330` — the reconstructor only handles `task.feature == PrepCategory.pdfIngestion.taskTypeKey`; returns `null` for `lesson_prep`, `background`, etc.
- `lib/features/teaching/services/tutor_service.dart:521-538` — `_enqueueAdherenceCheck` creates `IdleTask` with `feature: 'background'`, `taskType: 'background'`, closure capturing `_planOrchestrator`.
- `lib/features/teaching/services/tutor_service.dart:541-557` — `_enqueueWeakTopicAnalysis` creates `IdleTask` with `feature: 'background'`, `taskType: 'background'`, closure capturing `_masteryService`.
- `lib/features/teaching/services/tutor_service.dart:647-661` — `_enqueueNextTopicPrep` creates `IdleTask` with `feature: 'lesson_prep'`, `taskType: 'lesson_prep'`, `subjectId: session.subjectId`, closure capturing `this` and `_preGenerateLessonTool`.
- `lib/core/services/llm_agent/idle_executor.dart:191-199` — `IdleExecutor` constructor accepts an optional `taskReconstructor` parameter, but `AgentFactory.create()` (line 147-155) does not pass one.

## Solidification criteria

A student ends a tutoring lesson that enqueues post-lesson prep tasks, the tasks survive app termination via `init()`/`_persist()`, AND when restored on relaunch they actually execute (not drain as no-ops).

Concretely:

1. `AgentFactory.create()` (or the `llmAgentProvider`) calls `idleExecutor.setTaskReconstructor(...)` with a closure that recognizes the three post-lesson prep task types (`adherence_check`/`background`, `weak_topic_reanalysis`/`background`, `next_topic_lesson_prep`/`lesson_prep`) and rebuilds their executable closures using injectable/reconstructible services (`PlannerOrchestrator`, `MasteryGraphService`, `PreGenerateLessonTool`). Mirrors the IngestionProvider pattern at `bulk_ingestion_service.dart:276-349`.

2. The task reconstructor is wired **after** the owning services (`PlannerOrchestrator`, `MasteryGraphService`, `PreGenerateLessonTool`) are available — either in `AgentFactory.create()` (if those dependencies are added to its signature) or at the provider level (`llmAgentProvider`) where `ref.watch` can access them. It must NOT be a fire-and-forget: the reconstructor must be registered before `_tryExecuteNext` is polled on relaunch.

3. A unit test: enqueue an `IdleTask` with `taskFn: null`, `feature: 'lesson_prep'`, `taskType: 'lesson_prep'` onto an `IdleExecutor` that has a registered `TaskReconstructor`. Assert the task is **not** drained as a no-op — i.e., `isCompleted` is `false` after the poll and the reconstructor's closure is called. Contrast with the current behavior (drained as no-op at `idle_executor.dart:456`).

4. A unit test: enqueue an `IdleTask` with `taskFn: null`, `feature: 'background'` (adherence check). Same assertion — the task reconstructor rebuilds the closure and the task is not silently drained.

5. `flutter analyze` clean on touched files.

## This is NOT covered by

- `agent-factory-idle-executor-not-initialized.md` (open) — about `init()` never being called. This issue is about `setTaskReconstructor` never being called. `init()` fixes persistence; `setTaskReconstructor` fixes execution-after-restore.
- `prep-idle-executor-queue-not-persisted.md` (closed) — about the `IdleExecutor` class lacking Hive persistence entirely and the IngestionProvider not calling `init()`. Resolved; the class now has persistence and the ingestion provider calls `init()`. Did not mention `setTaskReconstructor` for the agent's path.
- `sysmon-idle-executor-lifecycle-untested.md` (closed) — about timer lifecycle tests, not task reconstruction.
- `prep-idle-executor-budget-gate-missing.md` (closed) — about the budget gate, not task reconstruction.
- `prep-enqueue-prep-tool-not-wired.md` (closed) — about `enqueuePrepTool` not being called from production. Resolved; `TutorService.endLesson` now calls `enqueuePrepTask`. This issue is about the *reconstruction* of restored tasks, not the enqueueing.
- `idle-executor-completetask-no-tokens.md` (closed) — about token aggregation in `_completeTask`, not task reconstruction.
