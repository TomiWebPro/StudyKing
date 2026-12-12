# AgentFactory.create() never calls idleExecutor.init() — mentor agent's prep task queue is in-memory only and lost on app termination

Status: claimed by sk-solidifier at 2026-10-20T14:23:26Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue):
> … Lesson pre-generation (blocks, examples, exercises, homework, recap) ahead of each scheduled lesson.
> … Mastery/plan refresh (weak-topic analysis, readiness scoring, roadmap adjustment proposals — never silent commits)."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel) — the
> existing task-manager portal is the UI, extended with category filters and budget bars.
> Reuse `IdleTask`/`LlmTask` types; do not invent a parallel tracker."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "'Prepare while I'm away' master switch + quiet-hours; per-syllabus opt-in."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal to
> view actively running inferencing task and for what purpose."

## Closeness

DRIFTING — the `IdleExecutor` class now has full Hive persistence (`init()` → `loadFromBox()` → `_persist()` on each mutation → `dispose()` flushes to disk), and the IngestionProvider's `IdleExecutor` calls `init()` (`ingestion_providers.dart:179`). The persistence infrastructure — the `HiveBoxNames.idleTasks` box, the `IdleTask.toPersistJson`/`fromPersistJson` serializers, the `_loadFromBox`/`_saveToBox`/`_persist`/`dispose` methods — all exist and are wired for the ingestion path.

However, `AgentFactory.create()` (the mentor agent's IdleExecutor, consumed by `llmAgentProvider` → `tutor_screen.dart:115`, `mentor_providers.dart:84`) calls `startIdleMonitoring()` but **never calls `init()`**. The `_box` field remains `null`; `_persist()` silently no-ops (guards on `box == null || !box.isOpen`); `startIdleMonitoring` resumes polling on app restart but finds an empty in-memory `_queue`. All prep tasks enqueued by `TutorService.endLesson()` (adherence check, weak-topic reanalysis, next-topic lesson prep) vanish when the process is terminated — silently, with no error.

The closed issue `prep-idle-executor-queue-not-persisted.md` targeted the IngestionProvider's `idleExecutorProvider` (`ingestion_providers.dart:163-182`) and the `IdleExecutor` class itself (no Hive box, no `init()`, no `_loadFromBox`/`_persist`). That issue is resolved: the class has persistence, and the ingestion provider calls `init()`. But the **agent's** `IdleExecutor` — created in `AgentFactory.create()` at `llm_agent.dart:147-156`, consumed via `llmAgentProvider` at `llm_agent_providers.dart:326-360` — was never part of that fix and remains uninitialized.

## Severity

Major — silently breaks the core "prepare while I'm away" promise (§4.2) for every student who ends a lesson and backgrounds the app. `TutorService.endLesson()` → `_enqueueBackgroundTasks` → `LlmAgent.enqueuePrepTask` → `IdleExecutor.enqueuePrepTool` enqueues three prep tasks (post-lesson adherence update, weak-topic reanalysis, next-topic lesson pre-generation). These tasks are added to the in-memory `_queue`, but `_persist()` does nothing (no box open), so they are lost when the OS terminates the process. The student sees zero progress the next morning; the `LlmTaskManagerScreen` shows no trace of these tasks (they were never promoted to `LlmTask` records because they were still queued in the IdleExecutor). No error is logged or surfaced — the work simply disappears.

## Affected area

- `lib/core/services/llm_agent/llm_agent.dart:147-156` — `AgentFactory.create()` constructs an `IdleExecutor` and calls `startIdleMonitoring()` (line 156) but **never calls `idleExecutor.init()`**.
- `lib/core/providers/llm_agent_providers.dart:326-360` — `llmAgentProvider` calls `AgentFactory.create(...)` (line 347) and never calls `init()` on the resulting agent's executor.
- `lib/core/services/llm_agent/idle_executor.dart:211-214` — `init()` opens `HiveBoxNames.idleTasks` and calls `_loadFromBox()`; **never invoked** for the agent's instance.
- `lib/core/services/llm_agent/idle_executor.dart:253-268` — `_saveToBox()` / `_persist()` guard on `_box == null || !box.isOpen`; with no `init()`, this is always a no-op for the agent's executor.
- `lib/core/services/llm_agent/idle_executor.dart:573-581` — `dispose()` calls `_persist()` then `stopIdleMonitoring()`; with `_box == null`, the flush is a no-op.
- `lib/features/teaching/services/tutor_service.dart:367` — `endLesson()` calls `_enqueueBackgroundTasks(session)` which enqueues three prep tasks via `enqueuePrepTask` (lines 522, 542, 649).
- `lib/features/teaching/presentation/tutor_screen.dart:115-116` — `final agent = ref.read(llmAgentProvider(studentId)); _tutorService.llmAgent = agent;` — no `init()` call after reading the provider.
- `lib/features/mentor/providers/mentor_providers.dart:84` — `agent: ref.watch(llmAgentProvider(studentId))` — no `init()` call.

Contrast with the IngestionProvider's idle executor, which IS correctly initialized:
- `lib/features/ingestion/providers/ingestion_providers.dart:179` — `executor.init();` then `executor.startIdleMonitoring();` then `ref.onDispose(executor.dispose)`.

## Description

The `IdleExecutor` class was recently given full Hive persistence to honor Vision Next-Term §4.2's "Prepare while I'm away" surviving app termination. The `init()` method opens the `idle_tasks` Hive box and restores any queued/running tasks from a previous process. The IngestionProvider's `idleExecutorProvider` correctly calls `init()` before `startIdleMonitoring()`.

However, `AgentFactory.create()` — which constructs the `IdleExecutor` used by the mentor agent (`LlmAgent`) and by `TutorService` for post-lesson prep — calls `startIdleMonitoring()` but **never calls `init()`**. The consequence:

1. `_box` stays `null` for the agent's IdleExecutor.
2. `_persist()` (called on every `enqueue`/`enqueuePrepTool`) is a no-op because it guards on `box == null || !box.isOpen`.
3. `startIdleMonitoring()` resumes the polling `Timer.periodic` on app restart, but the in-memory `_queue` is empty — no tasks are restored.
4. `dispose()` calls `_persist()` which again no-ops, so even explicit cleanup doesn't flush anything.
5. Post-lesson prep tasks enqueued by `TutorService.endLesson()` are silently lost on process termination.

The root cause is that `AgentFactory.create()` was not updated when the IdleExecutor persistence was added. The factory creates the executor and immediately starts monitoring it, but skips the persistence initialization that the IngestionProvider performs.

## Student impact

A student completes a tutoring lesson on Newton's Laws and ends it. `TutorService.endLesson()` → `_enqueueBackgroundTasks` enqueues three prep tasks onto the mentor agent's `IdleExecutor`: (a) post-lesson adherence check, (b) weak-topic reanalysis, (c) next-topic lesson pre-generation for their weakest topic. The student puts the app in their pocket. The OS terminates the process to reclaim memory.

When the student opens the app the next morning:
- The agent's `IdleExecutor._queue` is empty (init() was never called, so no tasks were persisted or restored).
- The `LlmTaskManagerScreen` shows no trace of the three prep tasks (they were `IdleTask`s in the queue, never promoted to `LlmTask` records since they hadn't started running).
- The next lesson was never pre-built — the lesson list for the weak topic is still empty, so the next tutoring session starts from scratch instead of with pre-built content.
- Adherence numbers are stale (the post-lesson check never ran).
- Weak-topic analysis is stale (the reanalysis never ran).

The student has no signal that work was lost. The §0 thesis ("preparation dominates tokens") is silently false for the post-lesson cohort.

## Steps to reproduce (real student journey)

1. Student enables "Prepare while I'm away" + quiet-hours in Settings → Preparation budget.
2. Student starts and completes a tutoring lesson via the conversation manager, exchanging several turns.
3. Student ends the lesson (`TutorService.endLesson`, `tutor_service.dart:352`). Per the code, `endLesson` calls `_enqueueBackgroundTasks` (line 367) which calls `_llmAgent!.enqueuePrepTask(...)` three times (lines 522, 542, 649) → `IdleExecutor.enqueuePrepTool` → adds three `IdleTask`s to `_queue` and calls `_persist()`.
4. Since `AgentFactory.create()` never called `idleExecutor.init()`, `_box` is `null`, and `_persist()` → `_saveToBox()` returns immediately (`box == null || !box.isOpen` at `idle_executor.dart:255`). No tasks are written to the `idle_tasks` Hive box.
5. Student backgrounds the app. The OS terminates the process (memory pressure).
6. Student relaunches the app. `llmAgentProvider` (llm_agent_providers.dart:347) calls `AgentFactory.create()` again, which calls `startIdleMonitoring()` but again never `init()`. `_loadFromBox()` is never called. The `_queue` is empty.
7. Observe: the three prep tasks from the previous session (adherence check, weak-topic reanalysis, next-topic lesson prep) are gone. The next lesson was never pre-generated.

## Expected per vision vs Actual

- **Expected (§4.2):** Prep tasks enqueued by the mentor agent's `IdleExecutor` survive app termination. On relaunch, `init()` opens the `idle_tasks` Hive box and restores all queued/pending tasks; the polling timer resumes and executes them once conditions clear (quiet-hours passed, CPU available, budget not exhausted). No task is silently lost.
- **Actual:** `AgentFactory.create()` (`llm_agent.dart:147-156`) creates the `IdleExecutor` and calls `startIdleMonitoring()` (line 156) but never `init()`. The `llmAgentProvider` (`llm_agent_providers.dart:347`) also never calls `init()`. The `idle_tasks` Hive box is never opened for the agent's executor; `_persist()` is a no-op; `_loadFromBox()` is never called. All agent-enqueued prep tasks are lost on termination.

## Code analysis (file:line)

- `lib/core/services/llm_agent/llm_agent.dart:147-156` — `AgentFactory.create()` constructs `IdleExecutor(...)` then calls `idleExecutor.startIdleMonitoring()` (line 156). **No `idleExecutor.init()` call.**
- `lib/core/services/llm_agent/llm_agent.dart:121-123` — `LlmAgent.dispose()` calls `_idleExecutor.dispose()` (which flushes `_persist()` + `stopIdleMonitoring()`), but since `init()` was never called, the flush is a no-op.
- `lib/core/services/llm_agent/idle_executor.dart:208-214` — `init()` opens `HiveBoxNames.idleTasks` box and calls `_loadFromBox()`; exists but **never invoked** by the agent factory.
- `lib/core/services/llm_agent/idle_executor.dart:253-268` — `_saveToBox()` guards on `_box == null || !box.isOpen`, returns early; `_persist()` schedules on `_saveChain` which resolves immediately when no box is open.
- `lib/core/services/llm_agent/idle_executor.dart:273-275` — `_persist()` appends to `_saveChain` but the chain is a no-op without a box.
- `lib/core/services/llm_agent/idle_executor.dart:289-292` — `startIdleMonitoring()` spawns `Timer.periodic` (foreground); resumes polling on restart but finds empty `_queue`.
- `lib/core/services/llm_agent/idle_executor.dart:573-581` — `dispose()` calls `_persist()`, `stopIdleMonitoring()`, `_listeners.clear()` — but `_persist()` is a no-op without `init()`.
- `lib/core/providers/llm_agent_providers.dart:326-360` — `llmAgentProvider` is a `Provider.family` that calls `AgentFactory.create(...)` (line 347); **no `init()` call**. No `ref.onDispose` that would help (the agent's `dispose` is never wired into Riverpod's lifecycle either — see `sysmon-idle-monitor-lifecycle-untested.md` for the timer-leak aspect).
- `lib/features/teaching/services/tutor_service.dart:367` — `endLesson()` calls `_enqueueBackgroundTasks(session)`.
- `lib/features/teaching/services/tutor_service.dart:514-519` — `_enqueueBackgroundTasks` calls `enqueuePrepTask` three times (lines 522, 542, 649).
- `lib/features/teaching/presentation/tutor_screen.dart:115-116` — reads `llmAgentProvider(studentId)` and assigns to `_tutorService.llmAgent`; no `init()` call.
- `lib/features/mentor/providers/mentor_providers.dart:84` — passes `agent: ref.watch(llmAgentProvider(studentId))` to `MentorService`; no `init()` call.

Contrast with the correctly-initialized IngestionProvider path:
- `lib/features/ingestion/providers/ingestion_providers.dart:179` — `executor.init();` ← **this call is missing from the agent path.**

This is NOT covered by:
- `prep-idle-executor-queue-not-persisted.md` (closed) — which was about the `IdleExecutor` class lacking persistence entirely and the IngestionProvider not calling `init()`. That issue is resolved; the class has persistence and the ingestion provider calls `init()`. It did not mention `AgentFactory.create()`.
- `sysmon-idle-monitor-lifecycle-untested.md` (closed) — about the timer lifecycle (`startIdleMonitoring`/`stopIdleMonitoring`) lacking tests, not about `init()` being missing.
- `prep-idle-executor-budget-gate-missing.md` (closed) — about the budget gate not being consulted, not about `init()`.

## Solidification criteria

When a student ends a tutoring lesson that enqueues post-lesson prep tasks, those tasks survive app termination and resume execution on the next app launch.

Concretely:
1. `AgentFactory.create()` calls `await idleExecutor.init()` after construction (before or after `startIdleMonitoring()`), mirroring the IngestionProvider at `ingestion_providers.dart:179`.
2. `llmAgentProvider` (`llm_agent_providers.dart`) wires the async `init()` properly (e.g., via a `FutureProvider` or an async init gate) so the agent is not used before its `IdleExecutor` is initialized, or `init()` is made fire-and-forget with the box opening before the first `_persist()` call.
3. `LlmAgent.dispose()` (or `ref.onDispose` in the provider) calls `idleExecutor.dispose()` — currently `LlmAgent.dispose` calls `_idleExecutor.dispose()` (line 122), but the provider at `llm_agent_providers.dart:326` is a plain `Provider` with no `ref.onDispose`, so `dispose()` may never be called; a behavioral test should verify the timer is cancelled and the queue is flushed on disposal.
4. A unit test: enqueue two `IdleTask`s via `LlmAgent.enqueuePrepTask` (or directly via `AgentFactory.create`'s `IdleExecutor`), simulate app restart (dispose → re-create → `init()`), assert the queue is restored with correct fields (`id`, `description`, `taskType`, `feature`, `subjectId`, `estimatedInputTokens`, `estimatedOutputTokens`).
5. `flutter analyze` clean on touched files.
