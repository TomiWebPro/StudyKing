# IdleExecutor/BulkIngestionService queues are in-memory only — all queued prep tasks are lost when the app is terminated

Status: claimed by sk-builder at 2026-10-20T12:43:30Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue): PDF/textbook parsing → knowledge base, question-bank expansion, lesson pre-generation, mastery/plan refresh."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "'Prepare while I'm away' master switch + quiet-hours; per-syllabus opt-in."

`docs/vision_next_term.md` §4.2 (live counters):
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel)."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal to view actively running inferencing task and for what purpose."

## Closeness: DRIFTING

The `IdleExecutor` defers heavy prep tasks under CPU pressure, defers during quiet-hours, enforces per-subject opt-in, and respects category budget caps — all verified and tested at the in-process level. The `LlmTaskManager` and `LlmUsageMeter` correctly persist their data to Hive boxes (`llm_tasks`, `llm_usage_records`). However, **the `IdleExecutor._queue` (the `List<IdleTask>` holding all pending/running tasks) and the `BulkIngestionService._jobs` (the `List<BulkIngestionJob>` tracking all bulk-import progress) are purely in-memory data structures with no Hive persistence and no `init()`/`dispose()`-aware save/load cycle.**

When the app is terminated — whether by the OS reclaiming memory, the user killing the app, or a device restart — the Riverpod provider tree is torn down, `IdleExecutor.dispose()` clears listeners and cancels the `Timer.periodic` (`idle_executor.dart:120-122,359-362`) without flushing the queue, and a fresh `IdleExecutor` is reconstructed on next launch via `idleExecutorProvider` (`ingestion_providers.dart:163-182`) with an **empty** `_queue`. All queued prep tasks — post-lesson adherence updates, weak-topic reanalysis, next-topic lesson pre-generation, and any in-flight bulk PDF ingestion jobs — vanish entirely.

This is not covered by the closed `vision-proactive-notifications-foreground-only.md`, which documents the foreground-only `Timer.periodic` limitation for *notifications* and proposes `zonedSchedule` / background-execution plugins as the fix. That issue's solidification criteria address notification delivery, not queue data persistence. The `idle-executor-completetask-no-tokens.md` issue covered token aggregation (now fixed), not queue survival across restarts. No open or closed issue proposes persisting the `IdleTask` queue to Hive.

## Severity

Major — silently breaks the core "prepare while I'm away" promise (§4.2). A student who enqueues 5 textbook PDFs and 3 prep tasks before closing the app expects them to process overnight. They never do; the queue is wiped on termination with no user-visible signal. The student sees zero progress the next morning, the `LlmTaskManagerScreen` shows no completed tasks, and the `BulkIngestionService` job list is empty. No error is logged or surfaced — the work simply disappears.

## Affected area

- `lib/core/services/llm_agent/idle_executor.dart:93` — `final List<IdleTask> _queue = [];` is in-memory only; no Hive box, no `init()`, no `_loadFromBox()`/`_persist()`.
- `lib/core/services/llm_agent/idle_executor.dart:115-118` — `startIdleMonitoring()` spawns `Timer.periodic` (foreground-only); no background survival mechanism.
- `lib/core/services/llm_agent/idle_executor.dart:359-362` — `dispose()` cancels the timer and clears listeners but does not flush the queue to disk.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:141` — `final List<BulkIngestionJob> _jobs = [];` is in-memory only; no Hive box, no persistence.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:377-381` — `dispose()` clears `_jobs` (`_jobs.clear()`) with no prior persistence.
- `lib/features/ingestion/providers/ingestion_providers.dart:163-182` — `idleExecutorProvider` constructs a fresh `IdleExecutor` on each provider read; no queue restoration from a Hive box.
- `lib/features/ingestion/providers/ingestion_providers.dart:189-195` — `bulkIngestionServiceProvider` constructs a fresh `BulkIngestionService` on each provider read; no job restoration.
- `lib/core/data/hive_box_names.dart` — no `idleTasks` or `bulkIngestionJobs` box exists.
- `lib/features/teaching/services/tutor_service.dart:514-519` — `endLesson()` → `_enqueueBackgroundTasks` enqueues into `IdleExecutor`, which is lost on termination.

## Description

The `IdleExecutor` and `BulkIngestionService` both maintain in-memory lists (`_queue` and `_jobs` respectively) that are the sole source of truth for queued/off-period prep work. Unlike `LlmTaskManager` (which persists `LlmTask` objects to `HiveBoxNames.llmTasks`), `LlmUsageMeter` (which persists records to `HiveBoxNames.llmUsageRecords`), `SessionRepository` (which persists `Session` objects to `HiveBoxNames.sessions`), and `BulkIngestionService`'s sibling systems, neither `IdleExecutor` nor `BulkIngestionService` has a Hive backing store. The `IdleTask` class has no `toJson`/`fromJson` or Hive adapter. The `BulkIngestionJob` class likewise has no persistence.

When the app restarts, the provider tree reconstructs these services with empty lists. Any tasks that were enqueued but not yet executed — or jobs that were in-progress with partial pipeline progress — are irretrievably lost. The `LlmTask` records created by `IdleExecutor._tryExecuteNext` only exist for tasks that *started running*; tasks that were still `queued` never made it to `LlmTaskManager` and therefore leave no trace.

## Student impact

A student uploads 6 textbook PDFs via the bulk ingestion screen and starts 2 next-topic lesson pre-generation tasks that are deferred (heavy, CPU pressure). They put the app in their pocket and go to sleep. During the night, the OS kills the StudyKing process to reclaim memory. When the student opens the app the next morning:
- The `BulkIngestionService` job list is empty — no progress is shown, all 6 PDFs must be re-uploaded.
- The `IdleExecutor._queue` is empty — the 2 deferred lesson-prep tasks never ran.
- The `LlmTaskManagerScreen` shows no trace of these tasks because they were never promoted to `LlmTask` records (they were still in the `IdleTask._queue`).
- The student has no signal that work was lost; the "Prepare while I'm away" promise silently failed.

## Steps to reproduce (real student journey)

1. Student enables "Prepare while I'm away" + quiet-hours in Settings → Preparation budget.
2. Student uploads 3 PDFs via the bulk import screen; `BulkIngestionService.enqueueBulk()` enqueues 3 `IdleTask`s onto the in-memory `IdleExecutor._queue` and creates 3 `BulkIngestionJob` entries in `_jobs`.
3. Student ends a tutoring lesson; `TutorService.endLesson()` → `_enqueueBackgroundTasks` enqueues 3 more prep tasks (adherence check, weak-topic reanalysis, next-topic lesson prep).
4. Student backgrounds the app. The OS terminates the process (memory pressure).
5. Student relaunches the app. The `idleExecutorProvider` rebuilds a fresh `IdleExecutor` with an empty `_queue` (`idle_executor.dart:93`). The `bulkIngestionServiceProvider` rebuilds a fresh `BulkIngestionService` with an empty `_jobs` (`bulk_ingestion_service.dart:141`).
6. Observe: the bulk ingestion screen shows zero jobs; the `LlmTaskManagerScreen` shows no queued tasks from the previous session. All 6 prep tasks are gone.

## Expected per vision vs Actual in code

- **Expected (§4.2):** "Prepare while I'm away" survives app termination. Queued `IdleTask`s and `BulkIngestionJob`s are persisted to Hive and restored on app launch. The student sees their enqueued prep jobs and bulk imports still in the queue, ready to resume when conditions allow (quiet-hours passed, CPU pressure cleared, budget available).
- **Actual:** `IdleExecutor._queue` (`idle_executor.dart:93`) and `BulkIngestionService._jobs` (`bulk_ingestion_service.dart:141`) have zero persistence. No `init()` method, no Hive box, no `toJson`/`fromJson`. On app restart, both are empty. There is no `IdleTask` Hive adapter or `BulkIngestionJob` Hive adapter in `lib/core/data/` or `hive_box_names.dart`.

## Code analysis (file:line)

- `lib/core/services/llm_agent/idle_executor.dart:93`: `final List<IdleTask> _queue = [];` — no Hive backing.
- `lib/core/services/llm_agent/idle_executor.dart:97-110`: `IdleExecutor` constructor — no `init()`, no box opening.
- `lib/core/services/llm_agent/idle_executor.dart:115-118`: `startIdleMonitoring` — `Timer.periodic` is foreground-only; does not survive termination.
- `lib/core/services/llm_agent/idle_executor.dart:359-362`: `dispose()` — clears listeners and stops timer; does not flush queue to disk.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:141`: `final List<BulkIngestionJob> _jobs = [];` — no Hive backing.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:377-381`: `dispose()` — `_jobs.clear()` without prior persistence.
- `lib/core/data/hive_box_names.dart:1-49` — no `idleTasks` or `bulkIngestionJobs` box name.
- `lib/features/ingestion/providers/ingestion_providers.dart:163-182` — `idleExecutorProvider` creates a bare `IdleExecutor` with no `init()` or load step.
- `lib/features/ingestion/providers/ingestion_providers.dart:189-195` — `bulkIngestionServiceProvider` creates a bare `BulkIngestionService` with no `init()` or load step.
- Contrast with `lib/core/services/llm_task_manager.dart:131-134` — `LlmTaskManager.init()` opens `HiveBoxNames.llmTasks` and `_loadFromBox()` restores tasks. No equivalent exists for `IdleExecutor` or `BulkIngestionService`.

## Solidification criteria

A student queues bulk PDF ingestion and prep tasks, then force-quits the app. On relaunch, the bulk ingestion screen still lists the jobs (with their last-known progress/status), the `IdleExecutor.queue` is restored from Hive with the queued tasks intact, and the `IdleExecutor.startIdleMonitoring` timer resumes polling — the deferred prep tasks run once conditions clear (quiet-hours passed, CPU available, budget not exhausted). No task is silently lost.

Concretely:
1. Add a Hive adapter for `IdleTask` (or a lightweight serializable representation) storing `id`, `description`, `createdAt`, `taskType`, `feature`, `subjectId`, `estimatedInputTokens`, `estimatedOutputTokens`, `requiresHeavy`, and a `payload` blob (the task closure must be reconstructed from `taskType`/`feature`, not serialized directly — see `PrepTool` registry pattern at `llm_agent.dart:24-34`).
2. Add a Hive adapter for `BulkIngestionJob` storing all fields (`id`, `fileName`, `title`, `filePath`, `sourceType`, `subjectId`, `generateQuestions`, `generateLessons`, `fullPipeline`, `studentId`, model IDs, `possibleTopics`, `processingStage`, `description`, `status`, `error`, `retryCount`, `startedAt`, `completedAt`, `sourceId`).
3. `IdleExecutor.init()` opens the box and restores `queued`/`running` tasks; `enqueue`/`enqueuePrepTool` persist on each mutation; `_tryExecuteNext` updates status on completion.
4. `BulkIngestionService.init()` restores jobs from box; `enqueueBulk`/`_processJob`/`_handleTransientFailure`/`retryJob`/`cancelJob` persist on each mutation.
5. A unit test: enqueue 2 `IdleTask`s + 1 `BulkIngestionJob`, call `dispose()` + simulate app restart (re-init), assert the queue and jobs are restored with correct fields.
6. Add `idleTasks` and `bulkIngestionJobs` entries to `HiveBoxNames.allBackupBoxes` / `allStudyDataBoxes`.
