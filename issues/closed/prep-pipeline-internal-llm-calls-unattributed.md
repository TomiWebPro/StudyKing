# BulkIngestionService pipeline LLM calls not attributed to pdf_ingestion in LlmUsageMeter

Status: claimed by vision-solidifier at 2026-10-17T22:20:38Z (took over from sk-vision-solidifier, stale)
## Vision ref

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of tokens**, not live
> chat. Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Per-category toggles + token caps (e.g. PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%,
> embeddings: 10%)."

> "Live counters: tokens + est. cost per category (extend `LlmUsageMeter` /
> `LlmTaskManager` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

`docs/vision_next_term.md` §4.4 (Acceptance criteria):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens > live tokens
> in `LlmUsageMeter` aggregates."

## Closeness: DRIFTING

The `enqueuePrepTool` wiring was added (`bulk_ingestion_service.dart:195-202`) so the
`IdleExecutor` parent task carries `feature: 'pdf_ingestion'` on the `LlmTaskManager` (for
the task-manager UI). **However, the `ContentPipeline`'s internal LLM calls** — made via
`_llmService.chat(feature: 'content_classification' | 'content_summarization' |
'question_generation' | 'syllabus_topic_extraction')` — are recorded on the
`LlmUsageMeter` with `taskType: LlmTaskType.fromFeature(feature)?.name`, which resolves to
`'classification'` / `'summarization'` / `'generation'` / `'classification'` — **not**
`'pdf_ingestion'` or `'background'`. The `IdleExecutor` does not bridge the parent task to the
`LlmUsageMeter` (`LlmTaskManager.completeTask()` never calls `LlmUsageMeter.recordUsage()`),
so `PrepBudgetService.spendingByCategory()` reads zero for the `pdf_ingestion` category.

The related closed issues (`budget-prep-tasktype-key-misalignment.md`,
`ingestion-bulk-enqueue-not-prep-tool.md`) resolved the `IdleExecutor.enqueue()` →
`enqueuePrepTool()` stamping on the `LlmTaskManager`, but did **not** address the
`ContentPipeline`'s internal LLM call attribution in the `LlmUsageMeter`. The agent-facing
`IngestPdfToKbTool` (`ingest_pdf_to_kb_tool.dart:147-156`) does call
`_usageMeter?.recordUsage(feature: 'pdf_ingestion', taskType: prepCategory.taskTypeKey)`
directly — but `BulkIngestionService` bypasses that tool and calls the pipeline directly.

## Severity

Major — the core token-economy thesis is broken for bulk PDF ingestion. Students cannot
see or steer PDF→KB token spend; the 40% cap is never enforced for bulk imports because
`PrepBudgetService.canSpend()` is never consulted on the pipeline path. The "prep dominates
live tokens" ratio test passes in unit tests (mocked data) but fails in production because
pipeline tokens land in `classification`/`generation`/`summarization` (treated as live).

## Affected area

- `lib/features/ingestion/services/content_pipeline.dart` — lines 759, 828, 904, 955: LLM
  calls use `feature: 'content_classification' | 'syllabus_topic_extraction' |
  'content_summarization' | 'question_generation'`
- `lib/features/ingestion/services/bulk_ingestion_service.dart` — lines 195-202, 225-242,
  301-308, 332-339: calls `ContentPipeline` directly via `enqueuePrepTool`, bypassing
  `IngestPdfToKbTool`'s direct `recordUsage` call
- `lib/core/services/llm/llm_chat_service.dart` — `_recordCompletion()` records
  `taskType: LlmTaskType.fromFeature(feature)?.name` for pipeline LLM calls
- `lib/core/services/llm/model_router.dart:44-90` — `fromFeature()` maps these features to
  non-prep task types (`classification`, `generation`, `summarization`)
- `lib/core/services/llm_usage_meter.dart:190-197` — `getTotalTokensPerTaskType()` groups
  by recorded `taskType` (no `pdf_ingestion` key)
- `lib/core/services/prep_budget.dart:216-223` — `spendingByCategory()` reads
  `byType['pdf_ingestion']` → 0
- `lib/core/services/llm_agent/idle_executor.dart:196-232` — parent task created on
  `LlmTaskManager` only; `completeTask()` does not bridge to `LlmUsageMeter`

## Description

- `BulkIngestionService.enqueueBulk()` (`bulk_ingestion_service.dart:195`) calls
  `_idleExecutor.enqueuePrepTool(...)` with `feature: PrepCategory.pdfIngestion.taskTypeKey`
  ('`pdf_ingestion`) and `taskType: PrepCategory.background.taskTypeKey` ('`background`').
- In `IdleExecutor._tryExecuteNext()` (`idle_executor.dart:196-200`), this creates a parent
  `LlmTask` on the `LlmTaskManager` with `feature: 'pdf_ingestion'`, `taskType: 'background'`.
- The parent task's callback runs `_processJob(job)` → `_pipeline.processFullPipeline()`
  (`content_pipeline.dart:225`), which internally calls `_llmService.chat()` with:
  - `feature: 'content_classification'` (`content_pipeline.dart:759`) →
    `LlmTaskType.classification` → taskType `'classification'`
  - `feature: 'syllabus_topic_extraction'` (`content_pipeline.dart:828`) →
    `LlmTaskType.classification` → taskType `'classification'`
  - `feature: 'content_summarization'` (`content_pipeline.dart:904`) →
    `LlmTaskType.summarization` → taskType `'summarization'`
  - `feature: 'question_generation'` (`content_pipeline.dart:955`) →
    `LlmTaskType.generation` → taskType `'generation'`
- Each of these LLM calls triggers `_recordCompletion` in `llm_chat_service.dart`, which calls
  `_usageMeter?.recordUsage(...)` with the pipeline's feature-based task type — **not**
  `pdf_ingestion` or `background`.
- The `IdleExecutor` aggregates child `LlmTask` tokens from `LlmTaskManager.tasks` onto the
  parent task (`idle_executor.dart:214-232`), but `LlmTaskManager.completeTask()`
  (`llm_task_manager.dart:204-215`) does **not** call `LlmUsageMeter.recordUsage()`.
- Result: `LlmUsageMeter.getTotalTokensPerTaskType()` has records under `'classification'`,
  `'generation'`, `'summarization'` — but **zero** under `'pdf_ingestion'`.

## Student impact

A student uploads 5 textbooks via bulk import. They open Settings → LLM Task Manager →
token-per-task-type chart, expecting to see their 40%-PDF→KB budget bar fill up. Instead,
`'pdf_ingestion'` reads zero and the tokens are scattered across `classification`,
`generation`, and `summarization` buckets. `PrepBudgetService.spendingByCategory()` returns
0 for `pdf_ingestion`, so the student's budget cap is never enforced for bulk imports.
The "prep dominates live tokens" ratio is skewed because pipeline tokens are counted as
live (non-prep) categories.

## Steps to reproduce (real student journey)

1. Student navigates to bulk PDF import and uploads 5 textbook PDFs.
2. `BulkIngestionService.enqueueBulk()` (`bulk_ingestion_service.dart:195`) enqueues via
   `enqueuePrepTool` with `feature: 'pdf_ingestion'`, `taskType: 'background'`.
3. `IdleExecutor._tryExecuteNext()` (`idle_executor.dart:196-200`) creates a parent `LlmTask`
   on the `LlmTaskManager` with `feature: 'pdf_ingestion'`, `taskType: 'background'`.
4. `_processJob()` → `_pipeline.processFullPipeline()` runs, making LLM calls with
   `feature: 'content_classification'`, `'question_generation'`, `'content_summarization'`,
   `'syllabus_topic_extraction'`.
5. Each `LlmService.chat()` call triggers `_recordCompletion` →
   `_usageMeter?.recordUsage(taskType: LlmTaskType.fromFeature(feature)?.name)` →
   records under `'classification'`, `'generation'`, `'summarization'` — **not** `'pdf_ingestion'`.
6. `IdleExecutor` aggregates child tokens onto the parent `LlmTask` but does **not** call
   `LlmUsageMeter.recordUsage()` for the aggregate.
7. Student opens Prep Budget or Task Manager → `pdf_ingestion` category shows 0 tokens;
   pipeline tokens are hidden in live categories.

## Expected per vision vs Actual

- **Expected:** Every LLM call made during `BulkIngestionService` pipeline execution is
  attributed to the `pdf_ingestion` prep category in `LlmUsageMeter.getTotalTokensPerTaskType()`,
  so `PrepBudgetService.spendingByCategory()['pdf_ingestion']` reflects real spend and
  `PrepBudgetService.canSpend()` is consulted before processing.
- **Actual:** Pipeline LLM calls are attributed to `classification`/`generation`/`summarization`
  (standard task types), not `pdf_ingestion`. The `IdleExecutor` parent task on
  `LlmTaskManager` carries `feature: 'pdf_ingestion'` but does not bridge to the `LlmUsageMeter`.
  `spendingByCategory()` returns 0 for `pdf_ingestion`.

## Code analysis (file:line)

- `lib/features/ingestion/services/bulk_ingestion_service.dart:195-202` — calls
  `enqueuePrepTool` with `feature: PrepCategory.pdfIngestion.taskTypeKey` and
  `taskType: PrepCategory.background.taskTypeKey`; the task callback runs
  `_processJob(job)` which calls the pipeline directly.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:225-242` — `_processJob`
  calls `_pipeline.processFullPipeline(...)`; no `LlmUsageMeter.recordUsage()` call with
  `pdf_ingestion` occurs.
- `lib/features/ingestion/services/content_pipeline.dart:759` —
  `_llmService.chat(feature: 'content_classification')` → `LlmTaskType.classification`.
- `lib/features/ingestion/services/content_pipeline.dart:828` —
  `_llmService.chat(feature: 'syllabus_topic_extraction')` → `LlmTaskType.classification`.
- `lib/features/ingestion/services/content_pipeline.dart:904` —
  `_llmService.chat(feature: 'content_summarization')` → `LlmTaskType.summarization`.
- `lib/features/ingestion/services/content_pipeline.dart:955` —
  `_llmService.chat(feature: 'question_generation')` → `LlmTaskType.generation`.
- `lib/core/services/llm/model_router.dart:44-90` — `fromFeature()` has no case mapping any
  of these pipeline features to `background` or `pdf_ingestion`; they resolve to
  `classification`/`summarization`/`generation`.
- `lib/core/services/llm/llm_chat_service.dart` — `_recordCompletion` records
  `taskType: LlmTaskType.fromFeature(feature)?.name` per LLM call.
- `lib/core/services/llm_usage_meter.dart:190-197` — `getTotalTokensPerTaskType()` groups
  by `record.taskType ?? 'unknown'`; no `pdf_ingestion` key is ever populated from the
  pipeline path.
- `lib/core/services/prep_budget.dart:216-223` — `spendingByCategory()` reads
  `byType['pdf_ingestion']` → 0.
- `lib/core/services/llm_agent/idle_executor.dart:214-232` — aggregates child `LlmTask`
  tokens onto parent task; `LlmTaskManager.completeTask()`
  (`llm_task_manager.dart:204-215`) does not call `LlmUsageMeter.recordUsage()`.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:147-156` — the agent-facing
  tool DOES call `_usageMeter?.recordUsage(feature: 'pdf_ingestion', taskType: 'pdf_ingestion')`
  directly; `BulkIngestionService` does not replicate this.

## Solidification criteria

A student uploads multiple PDFs via bulk import. `PrepBudgetService.spendingByCategory()['pdf_ingestion']`
reflects the real token spend from the pipeline's LLM calls (not zero), and
`PrepBudgetService.canSpend(PrepCategory.pdfIngestion, ...)` is consulted before processing.
The `LlmTaskManagerScreen` shows pipeline tokens under the `pdf_ingestion` category bucket,
and the "prep dominates live tokens" ratio holds in production (not just unit tests).

Concretely:
1. Either (a) `BulkIngestionService._processJob` records aggregate usage on the
   `LlmUsageMeter` with `feature: 'pdf_ingestion'` / `taskType: 'pdf_ingestion'` (or
   `'background'`), or (b) `ContentPipeline` is constructed with a `feature` override so
   its internal `_llmService.chat()` calls pass `feature: 'pdf_ingestion'` instead of
   `content_classification`/`question_generation`/`content_summarization`.
2. `IdleExecutor._tryExecuteNext()` (or `LlmTaskManager.completeTask`) bridges the parent
   task's `feature`/`taskType` to the `LlmUsageMeter` so `spendingByCategory()` sees the
   spend.
3. A service test on `PrepBudgetService.spendingByCategory()` fed real pipeline `LlmUsageMeter`
   records (with `content_classification` feature) shows nonzero `pdf_ingestion` spend after
   the fix.
