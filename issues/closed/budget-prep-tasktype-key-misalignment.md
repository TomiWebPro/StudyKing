# PrepBudgetService can never read live prep spend — PrepCategory taskTypeKeys never recorded by production meter
Status: claimed by sk-budget-wireup at 2026-10-16T03:44:46Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category (extend `LlmUsageMeter`/`LlmTaskManager`
> + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel) —
> the existing task-manager portal is the UI, extended with category filters and budget
> bars."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #2):
> "Student can halve PDF-parsing spend and see variant/plan prep continue within caps."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

## Closeness: FRAGILE

The `PrepBudgetService` primitive exists (`prep_budget.dart`) with `spendingByCategory()`
reading live from `LlmUsageMeter.getTotalTokensPerTaskType()` keyed by
`PrepCategory.taskTypeKey`. Unit tests pass because they mock the spend map directly with
the right keys. In **production, however, the disconnect is total**: `LlmUsageRecord.taskType`
is always set via `LlmTaskType.fromFeature(feature)?.name` (`llm_chat_service.dart:540`),
which only ever produces the standard task-type names — `tutor`, `mentor`, `classification`,
`generation`, `summarization`, `evaluation`, `transcription`, `background`. None of these
match the `PrepCategory.taskTypeKey` values `pdf_ingestion`, `question_variants`,
`lesson_prep`, `embeddings` — only `background` matches.

The `IdleExecutor` — the actual off-period queue — stamps every task with
`feature: 'idle_executor'` (`idle_executor.dart:101`), which maps to taskType `background`.
It never stamps a prep-category key, and it never consults `PrepBudgetService` before
executing. The four `PrepTool` subclasses that *do* use `prepCategory.taskTypeKey`
(`ingest_pdf_to_kb_tool.dart:131`, `enqueue_question_variants_tool.dart:???`,
`pre_generate_lesson_tool.dart:???`, `refresh_mastery_tool.dart:???`) exist as files but
are **not registered** in `llmAgentToolsProvider` (`llm_agent_providers.dart:27-83`), so
they are never invoked by the agent.

We are getting closer (the primitive + unit tests are solid), but the production wiring
that would make prep spend actually attributable to a category is absent. The budget
service can never see live prep spend — it always reads zero for every category except
`background`. The "halve PDF-parsing spend" acceptance criterion is unachievable in
production today.

## Severity

Major — the core token-economy thesis (§4: prep dominates tokens, student steers spend per
category) cannot function. Spend is unobservable per category and unenforceable; the
budget bars in `LlmTaskManagerScreen` always show zero for PDF ingestion, question variants,
lesson prep, and embeddings.

## Affected area

- `lib/core/services/llm/llm_chat_service.dart:540` — records `taskType` as
  `LlmTaskType.fromFeature(feature)?.name`, never producing `PrepCategory.taskTypeKey`
  values.
- `lib/core/services/llm/model_router.dart:44-71` — `fromFeature()` mapping has no
  `pdf_ingestion`/`question_variants`/`lesson_prep`/`embeddings` keys.
- `lib/core/services/llm_agent/idle_executor.dart:82-119` — `_tryExecuteNext()` stamps
  `feature: 'idle_executor'` (line 101) and `completeTask(taskId)` without tokensUsed
  (line 109); never calls `PrepBudgetService.canSpend()`.
- `lib/core/services/prep_budget.dart:149-156` — `spendingByCategory()` reads
  `byType[category.taskTypeKey]`, but the meter never has those keys in production.
- `lib/core/providers/llm_agent_providers.dart:27-83` — `llmAgentToolsProvider` registers
  11 interactive tools; the 4 `PrepTool` subclasses are not registered.
- `test/core/services/prep_budget_test.dart` — mocks `taskType` keys directly, masking the
  production disconnect.

## Student impact

A student sets "PDF→KB: 40%" in Settings. They upload a textbook and the mentor says
"Okay, I've queued PDF ingestion." The `PrepBudgetService` reads zero spend for
`pdf_ingestion` because `IdleExecutor` stamped the task as `background`. The budget bar
shows 0/200 000 tokens for PDF ingestion while the meter actually contains the tokens under
`background`. Halving the PDF cap changes nothing — the student cannot steer spend, and
overspend in one category is invisible.

## Steps to reproduce (real student journey)

1. Student opens Settings → Preparation budget and sets PDF→KB to 40%.
2. Student uploads a textbook; mentor says "I'll process it in the background."
3. `IdleExecutor.enqueue` runs the task; it stamps `feature: 'idle_executor'`
   → `LlmTaskType.fromFeature('idle_executor')` → `LlmTaskType.background` → taskType `'background'`.
4. The `PrepBudgetService.spendingByCategory()` call in `LlmTaskManagerScreen` reads
   `byType['pdf_ingestion']` → **0** (no record ever uses that key).
5. The budget bar for PDF→KB shows 0 tokens spent even though real tokens were consumed.

## Expected per vision vs Actual

- **Expected:** Off-period prep tasks are attributed to their prep category
  (`pdf_ingestion`, `question_variants`, `lesson_prep`, `embeddings`). The
  `PrepBudgetService` shows live per-category spend; `canSpend()` is consulted before
  spending; over-budget categories are denied.
- **Actual:** `IdleExecutor` stamps `feature: 'idle_executor'` → taskType `'background'`
  for all background work. The `PrepTool` subclasses that bridge correctly are not
  registered. `PrepBudgetService.spendingByCategory()` always returns 0 for every
  non-`background` category. `IdleExecutor` never calls `PrepBudgetService.canSpend()`.

## Code analysis

- `lib/core/services/llm/llm_chat_service.dart:534-541` —
  `_usageMeter?.recordUsage(..., taskType: LlmTaskType.fromFeature(feature)?.name)`
  — only standard task-type names are ever recorded.
- `lib/core/services/llm/model_router.dart:44-71` — `fromFeature()` has no case for
  `pdf_ingestion`, `question_variants`, `lesson_prep`, `embeddings`.
- `lib/core/services/llm_agent/idle_executor.dart:90-109` — system-monitor check exists
  but `PrepBudgetService` is never consulted; `feature: 'idle_executor'` (line 101)
  always maps to `background`.
- `lib/core/services/prep_budget.dart:149-156` — `spendingByCategory()` iterates
  `PrepCategory.values` and looks up `byType[category.taskTypeKey]`, which is always
  0 in production for all categories except `background`.
- `lib/core/providers/llm_agent_providers.dart:45-83` — 11 tools registered; 0 prep tools.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:109-132` — uses
  `feature: 'pdf_ingestion'` and `taskType: prepCategory.taskTypeKey`, but is never
  injected into the agent.

## Solidification criteria

A student uploads a PDF and the mentor enqueues ingestion. The `LlmTaskManagerScreen`
shows real-time spend under the "PDF→KB" budget bar (not `background`). `IdleExecutor`
consults `PrepBudgetService.canSpend()` before running a prep task and defers when the
category cap is exhausted. A unit test on `PrepBudgetService.spendingByCategory()` fed
real `LlmUsageMeter` records (stamped via `fromFeature`) shows that only `background`
is populated — proving the production disconnect is closed when `IdleExecutor` (or the
prep tool) stamps the correct category `taskTypeKey`.
