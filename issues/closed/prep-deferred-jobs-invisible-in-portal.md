# Prep: deferred (queued) prep jobs are invisible in the task-manager portal

Status: claimed by agent-build-20261024 at 2026-10-24T13:11:05Z (took over from vision-solidifier, stale)
- **Vision ref:** `docs/vision_next_term.md` §4.2 — "All prep jobs are visible tasks
  (queued → running → done/failed, retry/cancel) — the existing task-manager portal
  is the UI" — and the §0 token principle: "Students must be able to see and steer
  where tokens go."
- **Closeness:** FRAGILE (deviation). The prep *machinery* is fully built and tested
  (IdleExecutor quiet-hours / CPU-battery / per-subject / budget gates all defer tasks
  and the LlmTaskManagerScreen already shows queued/running/done/failed LlmTasks with
  retry/cancel + per-category budget bars + live counters). But prep jobs that are
  *deferred before they start executing* never become `LlmTask`s, so they do not
  appear in the portal at all. The deviation is getting closer on every axis except
  queued-task visibility.

## Severity
`MAJOR` — student cannot see paused prep work, so they cannot confirm a deferral (quiet
hours / CPU pressure / halved budget / disabled subject) is pending-vs-broken.

## Affected area
`lib/core/services/llm_agent/idle_executor.dart` (prep scheduler),
`lib/features/llm_tasks/presentation/llm_task_manager_screen.dart` +
`lib/features/llm_tasks/services/llm_task_service.dart` (task portal).

## Description
Per §4.2 the student must be able to tell, from the task portal, which prep jobs are
queued, running, done, or failed — and must be able to retry/cancel them. `IdleExecutor`
owns the off-period prep queue (`IdleTask` list, public `queue` getter + ChangeNotifier
listener API clearly intended for a UI sink), and it correctly defers a task whenever a
gate fails: quiet hours (`idle_executor.dart:419-425`), CPU/battery pressure
(`idle_executor.dart:430-435`), per-subject opt-out (`idle_executor.dart:444-452`), and
the prep-budget cap (`idle_executor.dart:464-478`). Each deferral path `return`s early
**before** an `LlmTask` is created. An `LlmTask` is only minted once a task clears every
gate and begins executing (`idle_executor.dart:506-517`).

The task portal, however, is fed exclusively by `LlmTaskManager` (which only ever holds
tasks created at execution time) and never reads `IdleExecutor.queue`:

- `LlmTaskManagerScreen.build` → `taskService.getAllTasks()` / `getActiveTasks()`
  (`lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:97-99`).
- `LlmTaskService.getAllTasks()` → `_manager.tasks`
  (`lib/features/llm_tasks/services/llm_task_service.dart:9`).
- `IdleExecutor.queue` (`lib/core/services/llm_agent/idle_executor.dart:326`) has no UI
  consumer anywhere in `lib/` (its only consumers are services that register
  `TaskReconstructor`s: `tutor_service.dart:147`, `llm_agent.dart:85`, and
  `bulk_ingestion_service.dart:266`).

Consequence: a prep job sitting in `IdleExecutor.queue` (deferred, not yet started) has
no representation in the portal. A deferred task is not logged as `failed`
(`idle_executor.dart:441-485` note: "Deferral is not a failure" — `error` stays null),
so it is also not surfaced via the failed-task snackbar at
`llm_task_manager_screen.dart:57-91`. The team's own test enshrines this invisibility:
`idle_executor_test.dart:740` asserts `expect(manager.tasks, isEmpty, reason: 'Deferred
task must not reach LlmTaskManager')` for a budget-exhausted task.

## Student impact
A student who enables quiet hours, halves their PDF-parsing budget (the §4.4 "halve
PDF spend" journey), toggles a syllabus off for prep, or simply lets a prep job sit while
the device is hot/battery-low will see an empty or stale task list with no indication
that work is pending and merely paused. This contradicts the §0 mandate that students
"see where tokens go" and §4.2's explicit "queued → running → done/failed" visibility —
they can steer the master toggle and sliders but cannot observe the effect on pending
prep jobs.

## Steps to reproduce (student journey)
1. Settings → "Prepare while I'm away" ON; set quiet hours 22:00–08:00; halve the
   "PDF → Knowledge base" slider (40% → 20%).
2. Trigger an off-period prep job that is heavy / PDF-category (e.g. queue an
   `ingest_pdf_to_kb` via the agent at 23:00).
3. Open the LLM Task Manager portal.

## Expected per vision vs Actual in code
- **Expected (§4.2):** a prep job appears in the portal in `queued` state
  (idle_executor.deferred, reason shown: quiet hours / CPU / budget / subject), with a
  cancel/retry affordance, and moves to `running` → `done` as the IdleExecutor polls.
- **Actual:** the portal shows only `LlmTask`s from `LlmTaskManager`
  (`llm_task_manager_screen.dart:98`; `llm_task_service.dart:9`); no `IdleExecutor`
  deferred task is bridged, so the list is empty until a job happens to start executing.
  The deferral is only written to logs at `d`/`w` (`idle_executor.dart:421`, `:431`,
  `:448`, `:472`) and is invisible to the student.

## Code analysis
- `lib/core/services/llm_agent/idle_executor.dart:326` — public `queue` getter (deferred
  tasks live here, unread by any UI).
- `lib/core/services/llm_agent/idle_executor.dart:419-425` — quiet-hours deferral returns
  before LlmTask creation.
- `lib/core/services/llm_agent/idle_executor.dart:430-435` — CPU/battery deferral returns
  before LlmTask creation.
- `lib/core/services/llm_agent/idle_executor.dart:444-452` — per-subject deferral returns
  before LlmTask creation.
- `lib/core/services/llm_agent/idle_executor.dart:464-478` — budget-cap deferral returns
  before LlmTask creation.
- `lib/core/services/llm_agent/idle_executor.dart:506-517` — `LlmTask` is only created
  after all gates pass (i.e. the task is about to run).
- `lib/core/services/llm_agent/idle_executor.dart:604-611` — `addListener`/`_notify`
  ChangeNotifier API (intended UI sink, never subscribed).
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:97-99` — portal reads
  only `taskService.getAllTasks()`/`getActiveTasks()`; no `idleExecutor` dependency.
- `lib/features/llm_tasks/services/llm_task_service.dart:9` — `getAllTasks()` →
  `_manager.tasks` only.
- `test/core/services/llm_agent/idle_executor_test.dart:740` — test asserts the deferred
  task "must not reach LlmTaskManager" (encodes the invisibility as expected behaviour).

## Solidification criteria (student-facing "done")
A prep job deferred by any IdleExecutor gate is visible in the LLM Task Manager portal:
1. Bridge `IdleExecutor.queue` (queued/deferred `IdleTask`s) into the portal — either by
   surfacing `IdleTask`s directly or by minting an `LlmTask` in `queued` status at
   enqueue time (not at execution time), carrying the deferral reason
   (quiet-hours / CPU / budget / subject-off).
2. Show `Status: queued (deferred: <reason>)` for these tasks, with a cancel affordance
   and a retry-now affordance.
3. A test asserting: when the budget cap is exhausted / quiet hours active, the
   `IdleExecutor` produces a visible queued task in the task-portal model (the inverse of
   the current `idle_executor_test.dart:740` assertion) — and that resuming (budget
   clears / quiet hours end / `processNext()`) transitions it `queued → running → done`.
4. No new public API throws; new bridging code is `Result<T>`-safe per `AGENTS.md`.
