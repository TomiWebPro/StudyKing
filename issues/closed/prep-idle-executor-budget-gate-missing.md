# IdleExecutor does not consult PrepBudgetService.canSpend before dequeuing prep tasks — over-budget tasks fail instead of deferring
Status: claimed by sk-vision-solidifier at 2026-10-17T21:25:56Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Per-category toggles + token caps (e.g. PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%,
> embeddings: 10%); defaults sensible, all editable."

> "Live counters: tokens + est. cost per category … over-budget warnings, pause/resume."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #2):
> "Student can halve PDF-parsing spend and see variant/plan prep continue within caps
> (widget test on settings + service test on enforcement)."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #2 cont.):
> "Heavy prep defers under simulated CPU pressure (fake monitor → scheduler test),
> resumes when pressure clears."

## Closeness: DRIFTING

The `PrepBudgetService` primitive (`prep_budget.dart:205-287`) exists with
`canSpend()`, `remainingFor()`, and `spendingByCategory()` read live off
`LlmUsageMeter.getTotalTokensPerTaskType()`. The four `PrepTool` subclasses
(`IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`,
`RefreshMasteryTool`) are all registered in `llmAgentToolsProvider`
(`llm_agent_providers.dart:182-208`) and each calls `budget.canSpend()` inside
its `execute()`.

**However, every canSpend check happens inside `PrepTool.execute()` — AFTER
`IdleExecutor._tryExecuteNext()` has already created and started the parent task
on `LlmTaskManager`.** The `IdleExecutor` itself has no `PrepBudgetService`
reference at all; `AgentFactory.create()` does not accept one; and
`llmAgentProvider` watches `prepBudgetServiceProvider` (line 72) only to inject
it into the PrepTool instances, never into the agent's `IdleExecutor`.

The result: when a category cap is exhausted, the `PrepTool.execute()` canSpend
check returns `{'success': false, 'error': 'Preparation budget exhausted …',
'deferrable': true}`, which `IdleExecutor`'s taskFn wrapper converts to a thrown
exception. The task is marked `"failed"` (not `"deferred"`), appears in the
task-manager portal with a failure error, and is never retried when budget
reopens — because no budget gate exists at the dequeue level to hold it in the
queue.

The closed issue `prep-budget-enforcement-missing.md` created the
`PrepBudgetService` primitive and explicitly listed "IdleExecutor/Settings
wiring to consult it before spending" as a deliberate follow-up increment — but
no follow-up issue was ever filed. The quiet-hours and per-subject opt-in gates
*were* subsequently wired (closed issues `budget-prep-quiet-hours-not-wired.md`
and `prep-per-subject-optin-never-enforced.md`), leaving the budget-cap gate as
the last unwired enforcement.

## Severity

Major — the core token-economy promise ("students must be able to see and steer
where tokens go") is broken for the highest-volume spend path. A student who
halves the PDF→KB cap to protect their API budget will still see PDF-ingestion
tasks run to completion (and then fail at the tool level), consuming tokens from
other categories or silently exhausting the intended cap. Over-budget prep tasks
surface as failures requiring manual retry instead of gracefully deferring.

## Affected area

- `lib/core/services/llm_agent/idle_executor.dart:44-88` — `IdleExecutor`
  constructor accepts `_llmTaskManager`, `_systemMonitor`, `_usageMeter`,
  `_shouldDeferForQuietHours`, `_isPrepEnabledForSubject` but has **no
  `PrepBudgetService` field**.
- `lib/core/services/llm_agent/idle_executor.dart:158-272` —
  `_tryExecuteNext()` checks quiet hours (line 169), heavy/system-monitor
  (line 180), and subject opt-in (line 194), then **proceeds directly to
  `LlmTaskManager.createTask` + `startTask` (lines 208-214) with no canSpend
  gate**. The canSpend call that does exist is inside each `PrepTool.execute()`,
  invoked only after the task is already running.
- `lib/core/services/llm_agent/llm_agent.dart:117-161` — `AgentFactory.create()`
  has no `PrepBudgetService` parameter; the `IdleExecutor` it constructs receives
  no budget reference.
- `lib/core/providers/llm_agent_providers.dart:242-272` — `llmAgentProvider`
  watches `prepBudgetServiceProvider` (line 72, in `llmAgentToolsProvider`) and
  injects it into the four PrepTool instances, but **does not pass it to
  `AgentFactory.create()`**, so the `IdleExecutor` cannot consult it.
- `lib/core/services/llm_agent/idle_executor.dart:135-141` — the `enqueuePrepTool`
  taskFn wrapper throws when `execute()` returns `success: false`, including the
  budget-exhausted case. The `'deferrable': true` flag is ignored.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:115-125` —
  `canSpend` check is at line 116, but `LlmTaskManager.createTask` +
  `startTask` happens at lines 127-133 (AFTER the check passes, inside the tool,
  but BEFORE in the IdleExecutor path the task is already created/started on
  LlmTaskManager at idle_executor.dart:208-214).

## Student impact

A student believes their PDF→KB budget is set to 40% of a 500K-token cap (200K
tokens). They upload several textbooks overnight. The `IdleExecutor` dequeues
each `IngestPdfToKbTool` prep task, creates a parent `LlmTask` on
`LlmTaskManager` marked as "running", and the tool's `execute()` calls
`canSpend(PrepCategory.pdfIngestion, …)`. If the 200K cap is already exhausted,
the tool returns `{'success': false, 'deferrable': true]`, the wrapper throws,
and `IdleExecutor` marks the task **"failed"** with error "Preparation budget
exhausted for pdf_ingestion." The student wakes to find failed tasks in their
task manager, not deferred ones. They must manually retry, and retrying will fail
again until budget frees up — but there is no automatic retry when the budget
window resets. Meanwhile, the "halve PDF-parsing spend and see variant/plan prep
continue within caps" acceptance criterion is broken: the student cannot halve
PDF spend because tokens were already spent before the gate fires, and variant/
plan prep is blocked by the same un-wired gate.

## Steps to reproduce (real student journey)

1. Student opens Settings → Preparation budget: sets PDF→KB to 40% (200K cap),
   Q-bank 30% (150K), lesson prep 20% (100K), embeddings 10% (50K), background
   10% (50K). Master switch ON.
2. Student uploads a textbook via the mentor ("I've uploaded my Chemistry
   textbook, please process it"). The mentor enqueues
   `LlmAgent.enqueuePrepTask(...)` → `IdleExecutor.enqueuePrepTool(...)` with
   `feature: 'pdf_ingestion'`, `taskType: 'pdf_ingestion'`,
   `subjectId: 'chemistry'`.
3. `IdleExecutor._tryExecuteNext()` fires on the next poll (or immediately on
   enqueue). It checks quiet hours, system monitor, subject opt-in — all pass.
   It **does not** check `PrepBudgetService.canSpend()`. It creates and starts
   the parent `LlmTask` on `LlmTaskManager`.
4. `_executeTask(next)` runs the taskFn, which calls
   `IngestPdfToKbTool.execute()`. The tool's `canSpend()` check (line 116)
   discovers the PDF→KB cap is exhausted (e.g. from a previous ingestion that
   pushed spend past 200K). It returns `{'success': false, 'deferrable': true}`.
5. The wrapper throws, `IdleExecutor` catches, and calls
   `manager?.failTask(taskId, e.toString())`. The task is now "failed", not
   "deferred".
6. Student opens LLM Task Manager. The PDF-ingestion task appears in the failed
   list with error "Preparation budget exhausted for pdf_ingestion." It is never
   retried automatically.

## Expected per vision vs Actual

- **Expected:** `IdleExecutor._tryExecuteNext()` calls
  `PrepBudgetService.canSpend(PrepCategory, estimatedTokens)` before creating the
  parent task on `LlmTaskManager`. When the budget is exhausted, the task is
  **deferred** (left in the queue, not started, no "failed" status) and retried
  on the next poll — so the student sees a "queued/deferred" task that resumes
  when the budget window resets, and other categories' prep continues within
  their caps. This realises §4.2 "over-budget warnings, pause/resume" and
  §4.4 #2 "halve PDF-parsing spend and see variant/plan prep continue within
  caps."
- **Actual:** The canSpend check lives only inside `PrepTool.execute()`, which
  runs after the task is already started on `LlmTaskManager`. Over-budget tasks
  always surface as "failed" with a manual-retry button, never as deferred. The
  student cannot verify that halving one category's cap preserves budget for the
  others, because tokens are consumed before the gate fires.

## Code analysis (file:line)

- `lib/core/services/llm_agent/idle_executor.dart:44-88` — constructor params:
  `_llmTaskManager`, `_systemMonitor`, `_shouldDeferForQuietHours`,
  `_isPrepEnabledForSubject`, `_usageMeter`. **No `PrepBudgetService` parameter.**
- `lib/core/services/llm_agent/idle_executor.dart:158-272` —
  `_tryExecuteNext()`:
  - Line 169-175: quiet-hours deferral (callback exists, wired).
  - Line 180-185: heavy/system-monitor deferral (wired).
  - Line 194-202: subject opt-in deferral (callback exists, wired).
  - Line 208-214: `manager?.createTask(...)` + `manager?.startTask(taskId)` —
    **no canSpend check before this point**.
  - Line 224: `await _executeTask(next)` — calls into PrepTool.execute() which
    has the canSpend check, but the task is already "running".
  - Line 263-265: catch block marks task as "failed" (`failTask`).
- `lib/core/services/llm_agent/llm_agent.dart:117-161` —
  `AgentFactory.create()` signature accepts `shouldDeferForQuietHours`,
  `isPrepEnabledForSubject`, `usageMeter`, `systemMonitor`, `taskManager`,
  `tools`, `modelId`, `studentId` — **no `prepBudgetService` parameter**;
  `IdleExecutor(...)` constructed at line 137 without a budget service.
- `lib/core/providers/llm_agent_providers.dart:72` —
  `final budgetService = ref.watch(prepBudgetServiceProvider);` is called in
  `llmAgentToolsProvider`, used only to inject into the four PrepTool
  constructors (lines 187, 194, 200, 207). Not passed to `AgentFactory.create()`
  at line 260.
- `lib/core/providers/llm_agent_providers.dart:267-269` — the quiet-hours and
  subject-opt-in callbacks are derived from `prepBudgetSettingsProvider` (the
  raw `PrepBudget`), not from `prepBudgetServiceProvider` (the service backed by
  the live meter). The canSpend capability requires the service (which reads
  live spend from `LlmUsageMeter`).
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:115-125` —
  `canSpend` check at line 116; `createTask` + `startTask` at lines 127-133.
  In the direct-agent-invoke path this is the correct sequence, but for the
  `IdleExecutor.enqueuePrepTool` path the task is already created/started at
  `idle_executor.dart:208-214` before this tool runs.
- `lib/core/services/llm_task_manager.dart:204-215` —
  `completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0})`
  defaults tokens to 0; `failTask(String taskId, String error)` at lines 217-228
  has no deferral semantics.
- `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:696-709` —
  `_llmTaskStatusLabel()` handles `queued`, `running`, `done`, `failed`,
  `cancelled` — there is no "deferred" or "budget-blocked" status to surface to
  the student.

## Solidification criteria

A student configures a 40% cap on PDF→KB (200K tokens), then enqueues two large
textbook ingestions. The first ingestion consumes most of the 200K budget. When
the second ingestion is dequeued, `IdleExecutor._tryExecuteNext()` consults
`PrepBudgetService.canSpend(PrepCategory.pdfIngestion, estimatedInputTokens +
estimatedOutputTokens)` **before** calling `LlmTaskManager.createTask`. Because
the cap is exhausted, the task is left in the queue (status `queued`, not
`running` or `failed`) and logged as "deferred — PDF→KB budget exhausted;
estimating N tokens remaining, will retry on next poll." The Q-bank variant-
generation task is enqueued next; its category still has budget, so it runs and
completes. When the PDF→KB budget window resets (or the student raises the cap),
the deferred ingestion task resumes on the next `IdleExecutor` poll and
completes successfully.

Concretely:
1. `IdleExecutor` gains a `PrepBudgetService?` field, injected via
   `AgentFactory.create()` from `llmAgentProvider` (which already watches
   `prepBudgetServiceProvider`).
2. In `_tryExecuteNext()`, after the subject-opt-in check and before
   `LlmTaskManager.createTask`, add:
   ```dart
   if (next.taskType != null && _budgetService != null) {
     final category = PrepCategory.values.firstWhere(
       (c) => c.taskTypeKey == next.taskType,
       orElse: () => PrepCategory.background,
     );
     final estimated = (next.requiresHeavy ? estimatedHeavyTokens : 0);
     if (!_budgetService.canSpend(category, estimated)) {
       _logger.d('Deferring task "${next.description}" — budget exhausted for ${category.taskTypeKey}');
       return;
     }
   }
   ```
   (IdleTask should carry `estimatedInputTokens` + `estimatedOutputTokens` from
   the PrepTool's estimates so the gate can check before creating the task —
   this is the "pre-run token estimate" the closed
   `prep-budget-enforcement-missing.md` explicitly noted as a prerequisite.)
3. The `enqueuePrepTool` path passes the PrepTool's `estimatedInputTokens` +
   `estimatedOutputTokens` onto the `IdleTask` so the gate has an estimate.
4. A unit test on `IdleExecutor` with a fake `PrepBudgetService` (canSpend →
   false) enqueues a prep task, calls `processNext()`, and asserts the task is
   **not** created on `LlmTaskManager` (no `createTask` call) and remains `queued`
   (not `failed`). A second test flips `canSpend` to true and asserts the task
   runs and completes.
5. An integration test matching the §4.4 #2 acceptance criterion: halve the
   PDF→KB cap, enqueue PDF ingestion + question-variant generation, assert only
   variant generation runs and the PDF task defers.
