# No per-category preparation budget: caps unenforceable and student cannot steer token spend
Status: claimed by sk-solidify-agent at 2026-10-15T19:24:33Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure) and §4.4
acceptance criteria #2:

> Settings → "Preparation budget": Per-category toggles + token caps
> (e.g. PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%, embeddings: 10%...).
> Live counters: tokens + est. cost per category...

> Student can halve PDF-parsing spend and see variant/plan prep continue
> within caps (widget test on settings + service test on enforcement).

`agent_must_read.md` §102–104 (token task transparency) and §4.3
(Heavy prep defers under simulated CPU pressure; prep tools declare
est. tokens + CPU class so the budget scheduler can order them).

## Closeness

DRIFTING → MISSING. The plumbing that the budget sits on already exists:
`LlmUsageMeter.getTotalTokensPerTaskType()` (lib/core/services/llm_usage_meter.dart:190)
aggregates tokens per `taskType`, and `LlmTaskManager`/`IdleExecutor`
track background tasks. But there is **no category-cap config**, **no**
`PrepBudget`/`enforcement` concept at all, and `IdleExecutor` never tags
tasks with a category (it stamps `feature: 'idle_executor', modelId:
'background'` with no `taskType`) — so the aggregate map is always empty
for background prep. The student therefore has no way to see or steer
where preparation tokens go, and nothing can deny overspend. This is
exactly the drift vision §4.2 forbids ("Students must be able to see and
steer where tokens go"). Getting closer would mean a testable, enforced
per-category budget; we are drifting by building meter plumbing without
the cap layer that makes it meaningful.

## Severity

Major — without caps, off-period preparation (the dominant token sink,
per the §4 token principle) can blow a student's OpenRouter/ailab budget
silently, and the student has no lever to throttle it.

## Affected area

`lib/core/services/` — no budget model; `llm_usage_meter.dart` aggregates
by task type but exposes no cap/enforcement; `idle_executor.dart` never
records a `taskType`. `lib/features/llm_tasks/` task-manager portal shows
tasks but no per-category budget counters.

## Description

StudyKing tracks LLM token usage per task type and runs background
preparation through `IdleExecutor`. Vision §4 requires the student to
allocate a preparation budget across categories (PDF→KB, question-bank
variants, lesson pre-generation, embeddings) with hard per-category caps,
see live remaining counters, and have spend denied when a category's cap
would be exceeded. None of that exists: there is no category-cap model,
no `canSpend`/`remainingFor` enforcement, and `IdleExecutor` does not tag
its tasks with a category so the meter's per-task-type aggregates are
unpopulated for preparation.

## Student impact

A student who sets "PDF→KB 40%" cannot actually enforce it: the system
keeps burning tokens on PDF ingestion while starving everything else, with
no counter to see the drift and no denial to stop it. "Halve PDF-parsing
spend and see variant/plan prep continue within caps" is impossible today.

## Steps to reproduce (real student journey)

1. Student opens Settings → Preparation budget and sets PDF→KB to 40%,
   Q-bank 30%, lesson prep 20%, embeddings 10%.
2. Student uploads a PDF and queues background prep (knowledge-base
   ingestion + question-variant generation + lesson pre-generation).
3. Observe: nothing enforces the split, no per-category remaining counter
   is exposed, and halving the PDF cap changes nothing because the cap is
   not modelled.

## Expected vs Actual

- Expected (vision §4.2/§4.4): a per-category token cap model with
  `remainingFor(category)` and `canSpend(category, tokens)` enforcement
  sourced from `LlmUsageMeter.getTotalTokensPerTaskType()`; halving one
  category's cap leaves the others' remaining counters intact.
- Actual: no category-cap model exists; `IdleExecutor` records no
  `taskType`; spend is unenforceable and unobservable per category.

## Code analysis

- `lib/core/services/llm_usage_meter.dart:190-197` —
  `getTotalTokensPerTaskType()`/`getTotalCostPerTaskType()` exist (the
  per-category aggregation the cap layer needs) but nothing consumes them
  as caps.
- `lib/core/services/llm_agent/idle_executor.dart:51-87` —
  `_tryExecuteNext` stamps `feature: 'idle_executor', modelId:
  'background'` and never records a category `taskType`; no budget
  consultation.
- `lib/core/services/llm_task_manager.dart:161-180` — tasks carry no
  category/cost-budget metadata.
- No `lib/core/services/prep_budget.dart`; no per-category cap anywhere.

## Solidification criteria

A testable `PrepBudget` config (vision-default category split) plus a
`PrepBudgetService` enforcing `canSpend` / `remainingFor` /
`spendingByCategory` read live off `LlmUsageMeter.getTotalTokensPerTaskType()`,
with unit + service tests proving: (a) halving one category's cap does not
reduce another category's remaining (§4.4 #2), (b) spend over a cap is
denied, (c) disabling the budget denies all spend, (d) `taskTypeKey`
bridges cleanly to `LlmUsageRecord.taskType`. This is the minimal,
self-contained enforcement primitive; `IdleExecutor`/Settings wiring to
consult it before spending is a deliberate follow-up increment (requires a
pre-run token estimate, which idle tasks do not yet carry).
