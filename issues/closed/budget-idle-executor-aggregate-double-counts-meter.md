# IdleExecutor aggregate recording double-counts tokens on the shared LlmUsageMeter

Status: claimed by budget-closer at 2026-10-20T09:22:30Z
## Vision ref

`docs/vision_next_term.md` §0 (Token principle):
> "**Token principle:** preparation of courses must take the **majority of tokens**, not live
> chat. Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Per-category toggles + token caps (e.g. PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%,
> embeddings: 10%)."
> "Live counters: tokens + est. cost per category … over-budget warnings, pause/resume."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #1):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens > live tokens
> in `LlmUsageMeter` aggregates (test proves the ratio)."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal
> to view actively running inferencing task and for what purpose."

## Closeness

DRIFTING. The token-economy infrastructure exists: `IdleExecutor` defers prep tasks
(§4.1/§4.3), `PrepBudgetService` reads live spend from `LlmUsageMeter` per task-type (§4.2),
and `PrepBudgetService.totalLiveTokens()` partitions prep vs. live. We are closer than
before — the per-call recording path (`_recordCompletion`), the taskType threading through
`LlmService.chat()`, and the `IdleExecutor` aggregate bridge were each individually fixed in
previous closed issues (`budget-prep-tasktype-key-misalignment.md`, `idle-executor-completetask-no-tokens.md`,
`prep-pipeline-internal-llm-calls-unattributed.md`).

However, the aggregate bridge introduced a **new double-counting path**: `IdleExecutor._tryExecuteNext`
records the pipeline's total tokens on the same shared `LlmUsageMeter` instance where each
per-call `_recordCompletion` already recorded those same tokens. `totalPrepTokens()` sums
every `PrepCategory.taskTypeKey` bucket, so the doubled tokens inflate prep totals to 2×
actual spend. The §0 thesis test ("prep dominates live") passes only because both sides of
the ratio are inflated together — the prep-vs-live ratio is numerically preserved by the
double-count, but the absolute numbers are wrong and the §4.2 per-category budget bars
consume caps at 2× the real rate.

## Severity

Major — corrupts the prep-vs-live ratio denominator and the per-category budget caps that
students steer in Settings (§4.2). The vision §0 thesis ("students must see where tokens go")
is numerically satisfied but physically distorted: a 12 000-token PDF ingestion appears as
24 000 tokens in the budget bar, silently burning twice the student's cap.

## Affected area

- `lib/core/services/llm_agent/idle_executor.dart:304-313` — the aggregate bridge that
  records `totalTokens` (summed from per-call `LlmTask.tokensUsed`) onto the shared
  `LlmUsageMeter`, after the per-call `_recordCompletion` recordings already happened.
- `lib/core/services/llm/llm_chat_service.dart:713-720` — `_recordCompletion` records
  per-call actual tokens on the **same** `LlmUsageMeter` instance (line 713:
  `_usageMeter?.recordUsage(...)`).
- `lib/core/services/prep_budget.dart:241-248` — `totalPrepTokens()` sums ALL
  `PrepCategory.taskTypeKey` values from `getTotalTokensPerTaskType()`, so both the
  per-call and aggregate recordings are counted.
- `lib/core/services/prep_budget.dart:259-269` — `totalLiveTokens()` sums non-PrepCategory
  buckets; since both doubled records fall under PrepCategory keys, `totalLiveTokens()`
  is 0 for these tasks (masking the inflation from the ratio).
- `lib/core/providers/llm_agent_providers.dart:76,336-337` — the **shared**
  `LlmUsageMeter` instance injected into both `IdleExecutor` and `LlmService` via
  `ref.watch(llmUsageMeterProvider)`.
- `lib/core/providers/llm_providers.dart:72,89` — `llmServiceProvider` creates `LlmService`
  with the **same** `usageMeter` instance.
- `lib/core/services/llm_agent/llm_agent.dart:143-149` — `AgentFactory.create` passes
  the same `usageMeter` to both `IdleExecutor` and the shared `LlmService`.
- `test/core/services/llm_agent/idle_executor_test.dart:1244-1248` — the test explicitly
  asserts the double-counting as "intended":

  ```dart
  // Double-count is the intended two-bucket design (§4.2/§4.4):
  // individuals live under 'background' so totalPrepTokens and
  // totalLiveTokens partition correctly.
  expect(budget.totalPrepTokens(), greaterThan(0));
  expect(budget.totalLiveTokens(), equals(0));
  ```

  The test at lines 1182-1251 asserts BOTH `byType['background'] == 1200` (from per-call
  recordings simulating the old `fromFeature` mapping) AND `byType['pdf_ingestion'] == 1200`
  (from the IdleExecutor aggregate bridge), for a single pipeline that actually spent 1200
  tokens. `totalPrepTokens()` therefore returns 2400.

## Description

The `IdleExecutor._tryExecuteNext` method was fixed (in closed issue
`prep-pipeline-internal-llm-calls-unattributed.md`) to aggregate token counts from
per-call `LlmTask` records and record them on the `LlmUsageMeter` so the parent task's
`feature`/`taskType` is visible to `PrepBudgetService.spendingByCategory()`. This
aggregate recording (lines 304-313) calls `_usageMeter.recordUsage(...)` with the
total tokens and the parent task's `taskType`.

But the per-call LLM services (`LlmService.chat()`, `LlmService.chatStream()`) already
recorded those exact same tokens on the **same shared `LlmUsageMeter`** instance via
`_recordCompletion` (lines 713-720). The aggregate is therefore not a correction or
redistribution — it is a **second, full recording** of the same physical tokens.

In production, when `IngestPdfToKbTool.execute()` calls
`_llmService.chat(feature: 'pdf_ingestion', taskType: 'pdf_ingestion')` (ingest_pdf_to_kb_tool.dart:170-176),
the per-call recording lands under `taskType: 'pdf_ingestion'`. After the pipeline
completes, `IdleExecutor._tryExecuteNext` records the aggregate (the sum of those same
per-call tokens) under `taskType: next.taskType` which is also `'pdf_ingestion'`
(passed via `enqueuePrepTask` at tutor_service.dart:656-657 for lesson prep, or
by the prep tool's `taskType` parameter). Both recordings target the same PrepCategory
key, and `totalPrepTokens()` counts both — yielding 2× the actual spend.

### Distinct from existing open issues

This gap is **NOT** covered by the two open issues in `issues/open/`:

1. **`mentor-prep-tools-execute-synchronously-during-live-conversation.md`** — about
   execution timing (prep tools running during live conversation instead of being
   deferred). This issue is about token accounting, not execution timing.

2. **`prep-tool-doubles-count-tokens.md`** (claimed) — about PrepTools recording
   **estimated** tokens separately from `LlmService` recording **actual** tokens under
   `'background'` via `fromFeature`. The fix is partially applied (3/4 PrepTools have `_usageMeter`
   marked unused; `LlmService.chat` now accepts a `taskType` override; `_recordCompletion`
   uses it at line 719). Even after that fix is fully applied, the `IdleExecutor`
   aggregate bridge at lines 304-313 will **still** record the same actual tokens a second
   time on the shared meter. The two issues have separate root causes and separate fix paths:
   the PrepTool issue is about *estimated vs actual*, while this issue is about
   *aggregate vs per-call actual* — both landing on the same `LlmUsageMeter`.

### Concrete production path

1. Student completes a lesson. `TutorService._enqueueBackgroundTasks` (tutor_service.dart:514)
   calls `_enqueueNextTopicPrep` (tutor_service.dart:647).
2. `_enqueueNextTopicPrep` calls `_llmAgent!.enqueuePrepTask(...)` with
   `feature: 'lesson_prep'`, `taskType: 'lesson_prep'` (tutor_service.dart:656-657).
3. `LlmAgent.enqueuePrepTask` delegates to `_idleExecutor.enqueuePrepTool` (llm_agent.dart:101).
4. `IdleExecutor._tryExecuteNext` creates a parent `LlmTask` with `taskType: 'lesson_prep'`
   (idle_executor.dart:264).
5. `PreGenerateLessonTool.execute()` calls `_lessonAgentService.generateLesson(feature: 'lesson_prep',
   taskType: 'lesson_prep')` → `LlmService.chat(feature: 'lesson_prep', taskType: 'lesson_prep')`
   (pre_generate_lesson_tool.dart:138-139; llm_chat_service.dart:500-509,738).
6. `_trackUsage` → `_recordCompletion` records **actual** tokens on the shared meter under
   `taskType: 'lesson_prep'` (llm_chat_service.dart:713-720).
7. After the pipeline completes, `IdleExecutor._tryExecuteNext` aggregates `totalTokens` from
   per-call LlmTasks (idle_executor.dart:282-290) and records them **again** on the same
   shared meter under `taskType: 'lesson_prep'` (idle_executor.dart:304-313).
8. `PrepBudgetService.totalPrepTokens()` (prep_budget.dart:241-248) sums all
   `PrepCategory.taskTypeKey` buckets → `byType['lesson_prep']` is 2× actual →
   `totalPrepTokens()` is 2× inflated.

## Student impact

A student opens Settings → LLM Task Manager / Prep Budget. After an overnight prep cycle,
the lesson-prep budget bar shows 2× the actual token spend (e.g. 24 000 instead of 12 000
for a single lesson pre-generation). Per-category caps are consumed at double the real rate,
so a student who sets a 40% PDF→KB cap burns through it twice as fast as expected. The §4.2
"halve PDF-parsing spend and see caps hold" acceptance criterion is undermined: halving the
cap halves the *false* total, not the *real* spend, so the student cannot calibrate. The
§4.4 thesis test ("prep dominates live tokens") passes because both sides are inflated
together, masking the physical inaccuracy from any automated check.

## Steps to reproduce (real student journey)

1. Student completes a lesson that triggers `TutorService._enqueueBackgroundTasks`.
2. `_enqueueNextTopicPrep` enqueues a `lesson_prep` prep task via `IdleExecutor.enqueuePrepTool`.
3. `IdleExecutor._tryExecuteNext` runs the task; `PreGenerateLessonTool.execute()` calls
   `LlmService.chat(feature: 'lesson_prep', taskType: 'lesson_prep')`, which records
   actual tokens on the shared `LlmUsageMeter` under `taskType: 'lesson_prep'`.
4. After completion, `IdleExecutor._tryExecuteNext` records the aggregate total tokens on
   the same `LlmUsageMeter` under `taskType: 'lesson_prep'` again (lines 304-313).
5. Student opens the Prep Budget screen. `PrepBudgetService.spendingByCategory()['lesson_prep']`
   shows 2× the actual token spend; the §4.2 budget bar is inflated; and the §4.4
   prep-vs-live ratio, while numerically correct, is physically distorted.

   Equivalently, the existing test at `idle_executor_test.dart:1182-1251` already
   demonstrates the doubled meter: `byType['background'] == 1200` AND
   `byType['pdf_ingestion'] == 1200` for a single 1200-token pipeline.

## Expected per vision vs Actual

- **Expected:** Each physical LLM call's tokens are recorded on `LlmUsageMeter`
  **exactly once**, under a single `taskType`. The `IdleExecutor` aggregate bridge
  serves the `LlmTaskManager.completeTask(tokensUsed:)` attribution (so the task-manager
  portal shows parent-task totals) but does **not** call `_usageMeter.recordUsage()`
  for the same tokens already recorded by `_recordCompletion`.
  `PrepBudgetService.totalPrepTokens()` equals the actual prep token spend; per-category
  budget bars reflect real consumption; the §4.4 thesis test holds against ground truth.
- **Actual:** `IdleExecutor._tryExecuteNext` (idle_executor.dart:304-313) calls
  `_usageMeter.recordUsage(...)` with the aggregate `totalTokens`, duplicating every
  per-call recording already made by `LlmService._recordCompletion` (llm_chat_service.dart:713-720).
  Both recordings target the shared `LlmUsageMeter` instance shared via
  `ref.watch(llmUsageMeterProvider)` (llm_agent_providers.dart:76,336; llm_providers.dart:72).
  `totalPrepTokens()` returns 2× actual prep spend for any pipeline where per-call
  recordings land under a PrepCategory key.

## Code analysis (file:line)

- `lib/core/services/llm_agent/idle_executor.dart:269-290` — snapshots per-call
  `LlmTask` IDs before execution, then sums `t.tokensUsed` from all newly-created tasks
  into `totalTokens`. These same tasks had their tokens recorded by `_recordCompletion`
  when the LLM calls completed.
- `lib/core/services/llm_agent/idle_executor.dart:304-313` — the aggregate bridge:
  ```dart
  if (_usageMeter != null && totalTokens > 0) {
    final inputTokens = totalTokens ~/ 2;
    _usageMeter.recordUsage(
      id: '${taskId}_aggregate_…',
      feature: next.feature ?? 'idle_executor',
      modelId: 'background',
      inputTokens: inputTokens,
      outputTokens: totalTokens - inputTokens,
      taskType: next.taskType ?? LlmTaskType.background.name,
    );
  }
  ```
  This records `totalTokens` (the sum of per-call actuals) as a **new**
  `LlmUsageRecord` on the same meter, duplicating what `_recordCompletion` already wrote.
- `lib/core/services/llm/llm_chat_service.dart:698-721` — `_recordCompletion` (called
  by `_trackUsage` at line 1154) records per-call actual tokens on the shared
  `_usageMeter` with `taskType: taskType ?? LlmTaskType.fromFeature(feature)?.name`.
  For prep features, the `taskType` override (now threaded through `chat()`) sets this
  to the PrepCategory key (e.g. `'pdf_ingestion'`, `'lesson_prep'`).
- `lib/core/services/prep_budget.dart:241-248` — `totalPrepTokens()` sums every
  `PrepCategory.taskTypeKey` from `getTotalTokensPerTaskType()`, counting both the
  per-call and aggregate records.
- `lib/core/services/prep_budget.dart:259-269` — `totalLiveTokens()` sums all non-PrepCategory
  buckets; both doubled records fall under PrepCategory keys, so `totalLiveTokens()`
  is 0 for these tasks — the §4.4 ratio test sees `prep > live` (2400 > 0) and passes,
  masking the 2× inflation.
- `lib/core/providers/llm_agent_providers.dart:76` — `usageMeter = ref.watch(llmUsageMeterProvider)`
  injected into the tools list.
- `lib/core/providers/llm_agent_providers.dart:336-337` — same `usageMeter` injected into
  `AgentFactory.create` → `IdleExecutor`.
- `lib/core/providers/llm_providers.dart:72,89` — same `usageMeter` injected into `LlmService`.
- `lib/core/services/llm_agent/llm_agent.dart:143-149` — `AgentFactory.create` passes the
  same `usageMeter` to both `IdleExecutor(usageMeter: usageMeter)` and (via `llmService`)
  to `LlmService`.
- `test/core/services/llm_agent/idle_executor_test.dart:1244-1248` — test asserts the
  double-count as intended:
  ```dart
  // Double-count is the intended two-bucket design (§4.2/§4.4):
  // individuals live under 'background' so totalPrepTokens and
  // totalLiveTokens partition correctly.
  expect(budget.totalPrepTokens(), greaterThan(0));
  expect(budget.totalLiveTokens(), equals(0));
  ```

## Solidification criteria

1. **Remove the meter double-recording** in `IdleExecutor._tryExecuteNext`: the aggregate
   bridge at lines 304-313 should **not** call `_usageMeter.recordUsage()` for tokens
   already recorded by per-call `_recordCompletion`. The aggregation to
   `LlmTaskManager.completeTask(tokensUsed:)` (lines 291-296) stays — that feeds the
   task-manager portal, not the meter. If the aggregate bridge is needed to attribute
   tokens to a parent category key that per-call recordings miss (e.g. pipeline internal
   calls using non-prep features — see closed `prep-pipeline-internal-llm-calls-unattributed.md`),
   then the fix is to record the aggregate **only** when per-call recordings did NOT
   already cover them (i.e. when per-call task types fall outside PrepCategory keys and
   the parent category key has zero per-call attribution).

2. **Update the test** at `idle_executor_test.dart:1182-1251`: assert that
   `totalPrepTokens()` equals the **actual** pipeline token spend (1200), not 2400. The
   comment "Double-count is the intended two-bucket design" must be removed and replaced
   with a verification that a single pipeline's tokens appear on the meter exactly once
   — either under the per-call category key (when `taskType` is passed to `chat()`) or
   under the aggregate key (when only the bridge records), but never both for the same
   tokens.

3. **Add a production-path test** that calls `LlmAgent.enqueuePrepTask` with a real
   (fake) `LlmService` that calls `chat(feature: 'lesson_prep', taskType: 'lesson_prep')`
   and records via `_recordCompletion`, then asserts `PrepBudgetService.totalPrepTokens()`
   equals the single call's token count (no 2× inflation).

4. **Verify the §4.4 thesis test** (`prep_budget_test.dart:346-402`) continues to pass
   with real (non-doubled) prep spend: `totalPrepTokens > totalLiveTokens` must hold
   without relying on 2× inflation of prep tokens.
