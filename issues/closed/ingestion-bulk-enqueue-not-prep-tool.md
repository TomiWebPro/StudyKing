# BulkIngestionService uses IdleExecutor.enqueue instead of enqueuePrepTool — prep tokens misattributed

Status: claimed by sk-prep-budget-builder at 2026-10-17T10:55:37Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent background queue): PDF/textbook parsing → knowledge base (chunk → embed → link to topics/syllabi)."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Per-category toggles + token caps (e.g. PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%, embeddings: 10%)."
> "All prep jobs are visible tasks (`queued → running → done/failed`, retry/cancel) — the existing task-manager portal is the UI, extended with category filters and budget bars. Reuse `IdleTask`/`LlmTask` types; do not invent a parallel tracker."
> "Per-syllabus opt-in."

`docs/vision_next_term.md` §4.3 (CPU / system monitoring + adequate prep tools):
> "Each tool declares est. tokens + needs-network/CPU class so the budget scheduler can order them."

`docs/vision_next_term.md` §4.4 (Acceptance criteria):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens > live tokens in `LlmUsageMeter` aggregates."
> "Student can halve PDF-parsing spend and see variant/plan prep continue within caps (widget test on settings + service test on enforcement)."

## Closeness: FRAGILE

The prep-tool wiring for `TutorService` post-lesson tasks was fixed in the recently-closed issue `prep-enqueue-prep-tool-not-wired.md`: `TutorService` now calls `LlmAgent.enqueuePrepTask(...)` (which delegates to `IdleExecutor.enqueuePrepTool(...)`) at `tutor_service.dart:481`, `501`, `579`, passing the correct `feature`, `taskType`, and `subjectId`.

However, **`BulkIngestionService` — the entry point for multi-PDF bulk import — still calls `_idleExecutor.enqueue()` directly** at three sites (`bulk_ingestion_service.dart:194`, `286`, `314`). The `enqueue()` method (`idle_executor.dart:91-108`) creates an `IdleTask` with `feature: null, taskType: null, subjectId: null`. In `_tryExecuteNext` (`idle_executor.dart:196-200`), the parent `LlmTask` is stamped `feature: 'idle_executor'` and `taskType: 'background'` instead of the correct prep category (`pdf_ingestion`). This means:

1. **Prep categorization is broken**: All bulk-PDF-ingestion tokens are attributed to the generic `background` bucket, never to `pdf_ingestion`. `PrepBudgetService.spendingByCategory()` reads zero for the `pdf_ingestion` category, so the student's 40% PDF→KB cap is never consulted.
2. **Per-subject opt-in is bypassed**: No `subjectId` is set on the `IdleTask`, so the `_shouldDeferForSubject` callback (which enforces vision §4.2 "per-syllabus opt-in") is never consulted for bulk ingestion.
3. **Token-economy thesis is broken**: The "prep dominates live tokens" ratio is skewed because bulk ingestion — a major token consumer — is hidden under `background` rather than correctly attributed to `pdf_ingestion`.

The closed issue `prep-enqueue-prep-tool-not-wired.md` was resolved for `TutorService` only; it never mentioned `BulkIngestionService`, and no current open or closed issue covers this specific call path.

## Severity

Major — Bulk PDF ingestion is one of the highest-token prep operations (Vision §4.1: "PDF/textbook parsing → knowledge base"). All tokens from bulk imports are misattributed to `background` instead of `pdf_ingestion`, silently bypassing the student's budgeting controls and the per-subject opt-in gate. A student who halves their PDF-parsing cap (Vision §4.4 acceptance criterion) would see no effect on bulk imports because `canSpend()` is never consulted for these tasks.

## Affected area

- `lib/features/ingestion/services/bulk_ingestion_service.dart:194-198` — `enqueueBulk()` calls `_idleExecutor.enqueue(...)` instead of `enqueuePrepTool(...)`.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:286-290` — retry path also calls `_idleExecutor.enqueue(...)`.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:314-318` — `retryJob()` also calls `_idleExecutor.enqueue(...)`.
- `lib/core/services/llm_agent/idle_executor.dart:91-108` — `enqueue()` signature: no `feature`/`taskType`/`subjectId` parameters; `IdleTask` created with these as null.
- `lib/core/services/llm_agent/idle_executor.dart:110-139` — `enqueuePrepTool()` signature: accepts `feature`, `taskType`, `subjectId` as required/optional parameters; wraps task for success/failure tracking.
- `lib/core/services/llm_agent/idle_executor.dart:196-200` — `_tryExecuteNext`: `feature: next.feature ?? 'idle_executor'`, `taskType: next.taskType ?? LlmTaskType.background.name`; for `enqueue()`-created tasks, always resolves to `'idle_executor'` / `'background'`.
- `lib/core/services/llm_agent/llm_agent.dart:72-77` — `enqueueBackgroundTask()` also delegates to `enqueue()` (not `enqueuePrepTool()`); `LlmAgent` exposes no method to call `enqueuePrepTool()`.
- `lib/core/services/llm_agent/llm_agent.dart:79-99` — `enqueuePrepTask()` (the fixed method) delegates to `enqueuePrepTool()`; **not accessible to `BulkIngestionService` which uses `IdleExecutor` directly**.
- `lib/core/services/llm/model_router.dart:82-88` — `fromFeature()` maps `'pdf_ingestion'` → `LlmTaskType.background` (correct when `feature` is set).
- `lib/core/services/llm_usage_meter.dart:189-196` — `getTotalTokensPerTaskType()` groups by `record.taskType ?? 'unknown'`.
- `lib/core/services/prep_budget.dart:230,248` — `totalPrepTokens()` and `totalLiveTokens()` aggregate by taskType; bulk-ingestion tokens land in `background` (live) instead of `pdf_ingestion` (prep).

## Student impact

A student has multiple textbooks to upload and uses the bulk import feature. After import, they open Settings → LLM Task Manager expecting to see how many tokens went to PDF→KB parsing under the `pdf_ingestion` category (Vision §4.2 live counters). Instead, all those tokens are attributed to the generic `background` bucket. The student's `PrepBudgetService.spendingByCategory()` reads zero for `pdf_ingestion`, so halving the PDF-parsing cap has no effect on bulk imports. The per-subject opt-in check is also bypassed — tokens are spent on a syllabus the student may have toggled off.

## Steps to reproduce (real student journey)

1. Student navigates to the bulk PDF import screen and uploads 5 syllabus/textbook PDFs.
2. `BulkIngestionService.enqueueBulk()` (`bulk_ingestion_service.dart:194`) calls `_idleExecutor.enqueue('Ingest "..."', () => _processJob(job), requiresHeavy: true)`.
3. `IdleExecutor.enqueue()` (`idle_executor.dart:91-108`) creates an `IdleTask` with `feature: null, taskType: null, subjectId: null`.
4. `_tryExecuteNext` (`idle_executor.dart:196-200`) creates the parent `LlmTask` with `feature: 'idle_executor'`, `taskType: 'background'`.
5. The ingestion pipeline runs LLM calls for classification/summarization/generation, all attributed to `idle_executor` / `background`.
6. Student opens Settings → LLM Task Manager → token-per-task-type chart. Observe: `'pdf_ingestion'` reads zero; `'background'` is inflated with PDF-parsing tokens.
7. Student halves the PDF→KB cap in Settings → Preparation budget. Observe: no effect on bulk imports because `PrepBudgetService.canSpend()` is never consulted for these tasks (the `enqueue()` path does not set `subjectId`, so per-subject opt-in is also bypassed).

## Expected per vision vs Actual

- **Expected:** `BulkIngestionService` enqueues bulk imports via `IdleExecutor.enqueuePrepTool()` (or a new `LlmAgent.enqueuePrepTask()` that `BulkIngestionService` can use), passing `feature: 'pdf_ingestion'`, `taskType: 'background'`, and `subjectId: <subject>`. The `LlmTaskManagerScreen` shows bulk-ingestion tasks categorized under `pdf_ingestion`. `PrepBudgetService.spendingByCategory()` reflects the spend in the correct budget bar. Per-subject opt-in is enforced.
- **Actual:** `BulkIngestionService` calls `_idleExecutor.enqueue()` (no `feature`/`taskType`/`subjectId`), creating tasks stamped `feature: 'idle_executor'` / `taskType: 'background'`. Prep categorization is never consulted; per-subject opt-in is bypassed.

## Code analysis

- `lib/features/ingestion/services/bulk_ingestion_service.dart:194-198`:
  ```dart
  await _idleExecutor.enqueue(
    'Ingest "${file.fileName}"',
    () => _processJob(job),
    requiresHeavy: true,
  );
  ```

- `lib/core/services/llm_agent/idle_executor.dart:91-108` — `enqueue()` does not accept `feature`/`taskType`/`subjectId`:
  ```dart
  Future<void> enqueue(
    String description,
    Future<void> Function() task, {
    bool requiresHeavy = false,
  }) async {
    final id = 'idle_${DateTime.now().millisecondsSinceEpoch}';
    _queue.add(IdleTask(
      id: id,
      description: description,
      createdAt: DateTime.now(),
      taskFn: task,
      requiresHeavy: requiresHeavy,
    ));  // ← feature: null, taskType: null, subjectId: null
  ```

- `lib/core/services/llm_agent/idle_executor.dart:110-139` — `enqueuePrepTool()` correctly accepts and propagates these:
  ```dart
  Future<void> enqueuePrepTool(
    String description,
    Future<Map<String, dynamic>> Function() task, {
    required bool requiresHeavy,
    required String feature,
    required String taskType,
    String? subjectId,
  }) async {
    ...
    _queue.add(IdleTask(
      ...
      feature: feature,
      taskType: taskType,
      subjectId: subjectId,
    ));
  ```

- `lib/core/services/llm_agent/idle_executor.dart:196-200` — the fallback logic that stamps defaults:
  ```dart
  final taskId = manager?.createTask(
        feature: next.feature ?? 'idle_executor',
        modelId: 'background',
        taskType: next.taskType ?? LlmTaskType.background.name,
      ) ??
      '';
  ```

- `lib/core/services/llm_agent/llm_agent.dart:72-77` — `enqueueBackgroundTask()` (still using `enqueue()`):
  ```dart
  Future<void> enqueueBackgroundTask(String description, Future<void> Function() task) {
    return _idleExecutor.enqueue(description, task, requiresHeavy: true);
  }
  ```

- `lib/core/services/llm_agent/llm_agent.dart:89-99` — `enqueuePrepTask()` (the fixed method, not accessible to `BulkIngestionService`):
  ```dart
  Future<void> enqueuePrepTask(
    String description,
    Future<Map<String, dynamic>> Function() task, {
    required bool requiresHeavy,
    required String feature,
    required String taskType,
    String? subjectId,
  }) {
    return _idleExecutor.enqueuePrepTool(description, task, ...);
  }
  ```

## Solidification criteria

A student uploads multiple PDFs via bulk import. The `LlmTaskManagerScreen` shows each bulk-ingestion task categorized as `pdf_ingestion` (not `background`), and `PrepBudgetService.spendingByCategory()` reflects the spend in the `pdf_ingestion` budget bar. The per-subject opt-in check is enforced (a syllabus the student toggled off is deferred, not processed).

Concretely:
1. Add a method on `LlmAgent` (e.g. `enqueuePrepTask`) that `BulkIngestionService` can use, OR have `BulkIngestionService` call `_idleExecutor.enqueuePrepTool()` directly — passing `feature: 'pdf_ingestion'`, `taskType: PrepCategory.pdfIngestion.taskTypeKey`, and `subjectId: <subject>`.
2. Update all three `enqueue()` call sites in `bulk_ingestion_service.dart` (lines 194, 286, 314) to use the prep-tool path.
3. `test/features/ingestion/services/bulk_ingestion_service_test.dart` — add a test asserting the enqueued `IdleTask` has `feature: 'pdf_ingestion'` and `taskType: 'background'` and `subjectId` set.
4. `test/core/services/llm_usage_meter_test.dart` — add a test recording usage with `feature: 'pdf_ingestion'` and asserting `getTotalTokensPerTaskType()` has a `background` key (not zero) and the `unknown` bucket is not inflated.
