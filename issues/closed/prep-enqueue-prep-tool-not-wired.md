# IdleExecutor.enqueuePrepTool is tested but never called from production — off-period prep tasks classified as "background"

Status: claimed by sk-vision-solidifier at 2026-10-17T02:54:11Z (took over from sk-prep-wiring, stale)
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent
> background queue): PDF/textbook parsing → knowledge base; Question-bank
> expansion; Lesson pre-generation; Mastery/plan refresh."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel)
> — the existing task-manager portal is the UI, extended with category filters and
> budget bars. Reuse `IdleTask`/`LlmTask` types; do not invent a parallel tracker."

`docs/vision_next_term.md` §4.3 (CPU / system monitoring + adequate prep tools):
> "Each tool declares est. tokens + needs-network/CPU class so the budget
> scheduler can order them."

## Closeness: FRAGILE

The production path that should enqueue prep tools for off-period execution is dead
code. `IdleExecutor.enqueuePrepTool` (lines 92–119) exists specifically to wrap a prep
tool's execution in an `IdleTask` stamped with the correct `feature` and `taskType` so
the `LlmTaskManager` records it under the right prep category (`lesson_prep`,
`pdf_ingestion`, `question_variants`, `background`) and `PrepBudgetService` can
attribute spend. It has 6 passing unit tests
(`idle_executor_test.dart:326–443`) proving the mechanism works — tasks get the
correct feature, taskType, `requiresHeavy` deferral, and `LlmTaskManager`
integration with proper success/failure tracking.

But **no production code in `lib/` ever calls `enqueuePrepTool`**. The only
production entry point for background tasks is `LlmAgent.enqueueBackgroundTask`
(`llm_agent.dart:72–77`), which delegates to `IdleExecutor.enqueue` (lines 73–90) —
a method that accepts no `feature` or `taskType` parameter. `_tryExecuteNext`
(lines 158–161) therefore stamps every task with `feature: 'idle_executor'` and
`taskType: LlmTaskType.background.name` ('background') instead of the specific prep
category.

This means post-lesson prep tasks enqueued by `TutorService` (adherence check, weak
topic reanalysis, next-topic lesson prep — `tutor_service.dart:450,463,476`) are
all recorded as generic `background` tasks. The prep tool's own budget-checking
(`PrepBudgetService.canSpend`) and category-attribution (`prepCategory.taskTypeKey`)
are never consulted because the tasks bypass `enqueuePrepTool` entirely.

The `IngestPdfToKbTool` doc at line 16 even claims it is "designed to be enqueued via
`[LlmAgent.enqueueBackgroundTask]`," but that path does not set `taskType` — so the
doc describes a wiring that silently mis-attributes spend to `background` rather than
the `pdf_ingestion` category.

We are getting closer on the prep primitive surface (tools exist, are registered, and
do correct attribution when called directly during mentor chat), but the off-period
enqueue path that vision §4.1 demands is never exercised in production — making the
`enqueuePrepTool` method and its tests dead code outside the test suite.

## Severity

Major — the token-economy thesis (§4: prep dominates tokens, student steers spend per
category) cannot function for production-triggered prep tasks. Off-period prep spend is
always attributed to the generic `background` bucket, never to `lesson_prep`,
`pdf_ingestion`, or `question_variants`, so `PrepBudgetService.spendingByCategory`
reads zero for those categories and `canSpend()` is never consulted before spending.

## Affected area

- `lib/core/services/llm_agent/idle_executor.dart:92-119` — `enqueuePrepTool`
  method: properly sets `feature`, `taskType`, and wraps the result for success/fail
  tracking. **Never called from any production file in `lib/`.**
- `lib/core/services/llm_agent/idle_executor.dart:73-90` — `enqueue` method:
  accepts no `feature` or `taskType` parameter; the `IdleTask` is created with
  `feature: null, taskType: null`.
- `lib/core/services/llm_agent/idle_executor.dart:158-161` —
  `_tryExecuteNext`: `feature: next.feature ?? 'idle_executor'`,
  `taskType: next.taskType ?? LlmTaskType.background.name`. For `enqueue`-created
  tasks, always resolves to `'idle_executor'` / `'background'`.
- `lib/core/services/llm/agent/llm_agent.dart:72-77` —
  `enqueueBackgroundTask` delegates to `IdleExecutor.enqueue` (not
  `enqueuePrepTool`); `LlmAgent` exposes no method to call `enqueuePrepTool`.
- `lib/features/teaching/services/tutor_service.dart:450,463,476` — three calls
  to `_llmAgent.enqueueBackgroundTask(...)` (adherence check, weak-topic
  reanalysis, next-topic prep) all go through the unattributed `enqueue` path.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:15-16` — doc
  claims enqueue via `LlmAgent.enqueueBackgroundTask`, but that path stamps
  `background` not `pdf_ingestion`.
- `lib/core/services/llm/model_router.dart:44-71` — `LlmTaskType.fromFeature()`
  has no case for `pdf_ingestion`, `question_variants`, `lesson_prep`, or
  `embeddings` — so even usage records from the LLM service would not map them
  correctly (though the prep tools bypass `fromFeature` by recording `taskType`
  directly, the `IdleExecutor` path does not).
- `test/core/services/llm_agent/idle_executor_test.dart:326-443` — 6 tests
  exercise `enqueuePrepTool` with correct feature/taskType/feature tracking but
  no production caller exists.

## Student impact

A student enables "Prepare while I'm away" with per-category caps (PDF→KB 40%,
lesson prep 20%, etc.) and finishes a lesson. `TutorService.endLesson()` enqueues
next-topic prep and weak-topic reanalysis as background tasks. The
`LlmTaskManagerScreen` shows them all as generic `background` tasks — the student
cannot see which tokens went to lesson prep vs. weak-topic analysis. The
`PrepBudgetService` budget bars for `lesson_prep` and `background` read zero while
the real prep tokens are hidden under the `background` bucket. Halving the lesson-prep
cap changes nothing because the cap is never consulted (the `canSpend` check lives
inside each prep tool's `execute()`, but those tools are never invoked from the
post-lesson path).

## Steps to reproduce (real student journey)

1. Student enables Settings → Preparation budget, sets caps, and completes a lesson.
2. `TutorService.endLesson()` calls `_enqueueBackgroundTasks` which calls
   `_llmAgent.enqueueBackgroundTask('Next topic lesson prep', ...)` at
   `tutor_service.dart:476`.
3. `LlmAgent.enqueueBackgroundTask` (`llm_agent.dart:72`) calls
   `_idleExecutor.enqueue(description, task, requiresHeavy: true)`.
4. `IdleExecutor.enqueue` (`idle_executor.dart:73`) creates an `IdleTask` with
   `feature: null, taskType: null`.
5. `_tryExecuteNext` (`idle_executor.dart:158`) creates a task with
   `feature: 'idle_executor'`, `taskType: 'background'` — no prep-category
   attribution.
6. Student opens `LlmTaskManagerScreen`. The task appears as "background" — the
   `PrepBudgetService.spendingByCategory` for `lesson_prep` reads 0.

## Expected per vision vs Actual

- **Expected:** `TutorService` enqueues post-lesson prep via a method that delegates
  to `IdleExecutor.enqueuePrepTool`, passing the prep tool's `feature` and
  `taskType` (e.g. `'lesson_prep'`, `'background'`). The `LlmTaskManagerScreen`
  shows the task categorized under the correct prep bucket. `PrepBudgetService.canSpend`
  is consulted before the task spends tokens.
- **Actual:** `LlmAgent` exposes only `enqueueBackgroundTask` (→ `enqueue`), which
  accepts no `feature`/`taskType`. `enqueuePrepTool` exists (tested, correct) but
  is never wired into `LlmAgent` or called from `lib/`. All post-lesson prep tasks
  are stamped `feature: 'idle_executor'`, `taskType: 'background'`.

## Code analysis

- `lib/core/services/llm_agent/idle_executor.dart:92-119` — `enqueuePrepTool`
  signature: accepts `feature` and `taskType` as required parameters; wraps the
  task function to extract `success`/`error` from the result map.
- `lib/core/services/llm_agent/idle_executor.dart:73-90` — `enqueue` signature:
  no `feature`/`taskType` parameters; `IdleTask` created with these as null.
- `lib/core/services/llm_agent/idle_executor.dart:158-161` —
  `feature: next.feature ?? 'idle_executor'`,
  `taskType: next.taskType ?? LlmTaskType.background.name`.
- `lib/core/services/llm_agent/llm_agent.dart:72-77` —
  `enqueueBackgroundTask` body: `return _idleExecutor.enqueue(description, task,
  requiresHeavy: true);` — no prep-tool variant exists on `LlmAgent`.
- `lib/features/teaching/services/tutor_service.dart:450` —
  `_enqueueAdherenceCheck` via `enqueueBackgroundTask`.
- `lib/features/teaching/services/tutor_service.dart:463` —
  `_enqueueWeakTopicAnalysis` via `enqueueBackgroundTask`.
- `lib/features/teaching/services/tutor_service.dart:476` —
  `_enqueueNextTopicPrep` via `enqueueBackgroundTask`.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:15-16` — doc
  claims `enqueueBackgroundTask` path; but `enqueueBackgroundTask` doesn't set
  taskType, contradicting the tool's own `taskType: prepCategory.taskTypeKey`
  attribution when called directly (`ingest_pdf_to_kb_tool.dart:112`).
- `test/core/services/llm_agent/idle_executor_test.dart:326-443` — 6 tests
  proving `enqueuePrepTool` sets correct feature/taskType and tracks
  `LlmTaskManager` integration.

## Solidification criteria

A student completes a lesson and `TutorService.endLesson()` enqueues prep via
`IdleExecutor.enqueuePrepTool` (exposed through a new `LlmAgent.enqueuePrepTask`
method or by routing `enqueueBackgroundTask` through `enqueuePrepTool` with the
prep tool's feature/taskType). The `LlmTaskManagerScreen` shows the task
categorized as `lesson_prep` (not `background`), and `PrepBudgetService`
reflects the spend in the correct budget bar. A unit test constructs
`LlmAgent` (or `IdleExecutor` directly), calls the production enqueue path with a
prep tool's feature and taskType, and asserts the `LlmTask` record has
`taskType == 'lesson_prep'` (not `'background'`). The 6 existing
`enqueuePrepTool` tests prove the mechanism; a new test proves the production
wiring reaches it.
