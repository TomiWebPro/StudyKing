# Lesson pre-generation LLM tokens misclassified as live `generation` — corrupts prep-vs-live token ratio

Status: claimed by solidifier at 2026-10-20T04:06:36Z
## Vision ref

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of
> tokens**, not live chat. Students must be able to see and steer where
> tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Per-category toggles + token caps (e.g. PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%,
> embeddings: 10%)."

> "Live counters: tokens + est. cost per category (extend `LlmUsageMeter` /
> `LlmTaskManager` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #1):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens >
> live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

## Closeness: DRIFTING

The off-period prep infrastructure for lesson pre-generation is wired end-to-end:
`TutorService._enqueueNextTopicPrep` (tutor_service.dart:619-631) calls
`_llmAgent.enqueuePrepTask` with `feature: 'lesson_prep'`, `taskType: 'lesson_prep'`;
`PreGenerateLessonTool` (pre_generate_lesson_tool.dart:68) declares
`PrepCategory.lessonPrep` and records ESTIMATED tokens under `taskType: 'lesson_prep'`
(pre_generate_lesson_tool.dart:142-151); the `IdleExecutor` bridge (idle_executor.dart:297-314)
records aggregate tokens under `taskType: 'lesson_prep'`. `PrepBudgetService` now has
`totalLiveTokens()` (prep_budget.dart:259-269) and `spendingByCategory()`.

However, the **actual** LLM call inside `LessonAgentService.generateLesson()` uses
`feature: 'lesson_agent'` (lesson_agent_service.dart:114), and
`LlmTaskType.fromFeature('lesson_agent')` returns `LlmTaskType.generation`
(model_router.dart:56-64, line 62). The `LlmService._recordCompletion` method
(llm_chat_service.dart:695-702) records the actual per-call tokens on the
`LlmUsageMeter` with `taskType: LlmTaskType.fromFeature('lesson_agent')?.name` — i.e.
`"generation"`, a **live** task type. Since `generation` is not a
`PrepCategory.taskTypeKey` (`pdf_ingestion`, `question_variants`, `lesson_prep`,
`embeddings`, `background`), `PrepBudgetService.totalLiveTokens()` counts these
tokens as live. The `IdleExecutor` bridge's own comment acknowledges this:
"Individual LLM calls inside the task already record on the meter under sub-feature
task types (e.g. 'classification'); this aggregate record makes the parent's taskType
visible to spendingByCategory()" (idle_executor.dart:299-302) — it is a compensating
record, not a fix for the per-call misattribution.

We are getting closer (the IdleExecutor bridge + prep-tool registration + fromFeature
prep-category cases are all present), but the `lesson_agent` feature still maps to
`generation` (live) in `fromFeature`, so actual lesson-prep tokens leak into the live
bucket. This causes two compounding defects:

1. **Misattribution**: actual lesson-prep LLM tokens are counted as LIVE `generation`
   tokens, inflating `totalLiveTokens()` and corrupting the "prep > live" ratio.
2. **Double counting**: `PreGenerateLessonTool` records ESTIMATED tokens under
   `lesson_prep` (pre_generate_lesson_tool.dart:142-151), and the `IdleExecutor`
   bridge records AGGREGATE ACTUAL tokens under `lesson_prep` (idle_executor.dart:304-313),
   while the LLM service ALSO records the same actual tokens under `generation`
   (llm_chat_service.dart:695-702). The `lesson_prep` bucket thus contains both
   estimated and aggregate-actual counts.

This gap is distinct from the closed issue `prep-pipeline-internal-llm-calls-unattributed.md`,
which covers the `ContentPipeline`'s internal LLM calls (`content_classification`,
`s yllabus_topic_extraction`, `content_summarization`, `question_generation`). The
`lesson_agent` feature used by `LessonAgentService` is a separate code path with a
separate feature string that was never addressed.

## Severity

Major — the core token-economy thesis (§4: prep dominates tokens, student steers
spend per category) is corrupted for lesson pre-generation. Actual lesson-prep tokens
are hidden under the live `generation` bucket; the `lesson_prep` budget cap tracks
estimated tokens (not actual spend); and the prep-vs-live ratio is inflated on both
sides (prep via double counting, live via misattributed actuals).

## Affected area

- `lib/core/services/llm/model_router.dart:56-64` — `fromFeature('lesson_agent')` maps to `LlmTaskType.generation` (live), not to a prep category.
- `lib/features/lessons/services/lesson_agent_service.dart:41` — `taskType = LlmTaskType.fromFeature('lesson_agent')?.name` resolves to `'generation'`.
- `lib/features/lessons/services/lesson_agent_service.dart:43-47` — creates `LlmTask` with `feature: 'lesson_agent'`, `taskType: 'generation'`.
- `lib/features/lessons/services/lesson_agent_service.dart:110-115` — `_generateLessonBlocks()` calls `_llmService.chat(feature: 'lesson_agent')`.
- `lib/core/services/llm/llm_chat_service.dart:695-702` — `_recordCompletion` records actual per-call tokens on `LlmUsageMeter` with `taskType: 'generation'`.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:142-151` — records ESTIMATED tokens under `taskType: 'lesson_prep'` (correct category, but estimated not actual).
- `lib/core/services/llm_agent/idle_executor.dart:297-314` — bridges AGGREGATE tokens under `taskType: 'lesson_prep'` as a compensating record, but per-call tokens remain under `generation`.
- `lib/core/services/prep_budget.dart:259-269` — `totalLiveTokens()` sums all non-prep-category task types; `generation` is not a `PrepCategory.taskTypeKey`, so lesson-prep actual tokens are counted as live.
- `lib/features/lessons/services/lesson_agent_service.dart:298-335` — `generateLessonFromSource()` also uses `feature: 'lesson_agent'` (line 311), so source-grounded prep lessons have the same misattribution.

## Description

1. Student completes a lesson. `TutorService.endLesson()` calls `_enqueueBackgroundTasks`
   (tutor_service.dart:363), which calls `_enqueueNextTopicPrep` (tutor_service.dart:534, 617).

2. `_enqueueNextTopicPrep` (tutor_service.dart:619-631) calls
   `_llmAgent.enqueuePrepTask(...)` with `feature: 'lesson_prep'`, `taskType: 'lesson_prep'`,
   `subjectId: session.subjectId`.

3. `LlmAgent.enqueuePrepTask` (llm_agent.dart:100-111) delegates to
   `IdleExecutor.enqueuePrepTool` with the same `feature`/`taskType`.

4. `IdleExecutor._tryExecuteNext()` (idle_executor.dart:184-266) creates a parent
   `LlmTask` with `feature: 'lesson_prep'`, `taskType: 'lesson_prep'` on the
   `LlmTaskManager`, then executes the task closure.

5. The task closure runs `generateNextTopicLesson(session)` (tutor_service.dart:572-579),
   which calls `PreGenerateLessonTool.execute(...)` (pre_generate_lesson_tool.dart:126).

6. `PreGenerateLessonTool.execute()` calls `LessonAgentService.generateLesson()`
   (pre_generate_lesson_tool.dart:126-131), which calls `_llmService.chat(feature: 'lesson_agent')`
   (lesson_agent_service.dart:110-115).

7. Inside `_llmService.chat` → `_callOpenRouter` (or `_callOllama`/`_callOpenAI`),
   a child `LlmTask` is created with `taskType: LlmTaskType.fromFeature('lesson_agent')?.name`
   = `'generation'` (llm_chat_service.dart:719, 852, 899, 988, 1029). The LLM call
   completes and `_recordCompletion` (llm_chat_service.dart:679-703) records ACTUAL
   tokens on the `LlmUsageMeter` with `taskType: 'generation'` (llm_chat_service.dart:701).

8. `LessonAgentService.generateLesson()` also creates its own `LlmTask` with
   `feature: 'lesson_agent'`, `taskType: 'generation'` (lesson_agent_service.dart:42-47)
   and completes it with aggregated child-task tokens (lesson_agent_service.dart:89-93).

9. `PreGenerateLessonTool.execute()` records ESTIMATED tokens (11000) on the
   `LlmUsageMeter` with `taskType: prepCategory.taskTypeKey` = `'lesson_prep'`
   (pre_generate_lesson_tool.dart:142-151).

10. `IdleExecutor._tryExecuteNext()` (idle_executor.dart:276-314) aggregates tokens from
    child `LlmTask` records and bridges them to the `LlmUsageMeter` with
    `taskType: next.taskType` = `'lesson_prep'` (idle_executor.dart:304-313).

Result on the `LlmUsageMeter`:
- **Record A** (actual per-call tokens): `taskType: 'generation'` (live) — from step 7
- **Record B** (estimated tokens): `taskType: 'lesson_prep'` (prep) — from step 9
- **Record C** (aggregate actual tokens): `taskType: 'lesson_prep'` (prep) — from step 10

`PrepBudgetService.totalLiveTokens()` (prep_budget.dart:259-269) sums all task-type
buckets that are NOT in `PrepCategory.taskTypeKey` values. Since `'generation'` is not
a prep category, **Record A's tokens are counted as live** — the actual lesson-prep
tokens are inflated into the live bucket. And `lesson_prep` contains both Record B
(estimated) and Record C (aggregate actual), creating double counting.

## Student impact

A student enables "Prepare while I'm away" with default caps (lesson prep: 20% of
500 000 tokens = 100 000). After completing several lessons, the student opens
Settings → LLM Task Manager and sees the token-per-task-type chart. They cannot
distinguish how many tokens went to actual lesson pre-generation vs. live `generation`
tasks, because the lesson-prep tokens are hidden under the `generation` (live) bucket.
The "prep dominates tokens" ratio (vision §0/§4.4) is corrupted: live tokens are
inflated by lesson-prep actuals, and the `lesson_prep` budget bar shows both estimated
and actual-aggregate tokens (double counted). The student cannot accurately halve or
verify their lesson-prep spend because actual spend is split across two buckets.

## Steps to reproduce (real student journey)

1. Student configures an API key and model in Settings.
2. Student completes a teaching lesson; `TutorService.endLesson()` →
   `_enqueueBackgroundTasks` → `_enqueueNextTopicPrep` enqueues next-topic lesson prep
   with `feature: 'lesson_prep'`, `taskType: 'lesson_prep'` (tutor_service.dart:619-631).
3. `IdleExecutor._tryExecuteNext()` creates a parent `LlmTask` with `taskType: 'lesson_prep'`
   (idle_executor.dart:261-266) and executes the prep task.
4. `PreGenerateLessonTool.execute()` → `LessonAgentService.generateLesson()` →
   `_llmService.chat(feature: 'lesson_agent')` (lesson_agent_service.dart:114).
5. `_recordCompletion` records actual tokens with `taskType: LlmTaskType.fromFeature('lesson_agent')?.name`
   = `'generation'` (llm_chat_service.dart:701).
6. `PreGenerateLessonTool` records ESTIMATED tokens with `taskType: 'lesson_prep'`
   (pre_generate_lesson_tool.dart:142-151).
7. `IdleExecutor` bridges aggregate tokens with `taskType: 'lesson_prep'`
   (idle_executor.dart:304-313).
8. Student opens `LlmTaskManagerScreen`. `PrepBudgetService.totalLiveTokens()` includes
   the `generation` bucket — which now contains actual lesson-prep tokens. The
   prep-vs-live ratio shows inflated live tokens and double-counted prep tokens.

## Expected per vision vs Actual in code

- **Expected (vision §0):** All LLM tokens consumed during lesson pre-generation
  (via `PreGenerateLessonTool` → `LessonAgentService.generateLesson()`) are attributed
  to the `lesson_prep` prep category in `LlmUsageMeter.getTotalTokensPerTaskType()`,
  so `PrepBudgetService.spendingByCategory()['lesson_prep']` reflects real actual
  spend and `totalLiveTokens()` excludes lesson-prep tokens. The student can steer
  lesson-prep spend with an accurate cap and verify the "prep > live" ratio.
- **Actual:** `LessonAgentService.generateLesson()` calls `_llmService.chat(feature:
  'lesson_agent')` (lesson_agent_service.dart:114), and `LlmTaskType.fromFeature('lesson_agent')`
  returns `LlmTaskType.generation` (model_router.dart:62). Actual lesson-prep tokens
  are recorded under `taskType: 'generation'` (a live category) by `_recordCompletion`
  (llm_chat_service.dart:701). `PrepBudgetService.totalLiveTokens()` includes these
  tokens as live because `'generation'` is not a `PrepCategory.taskTypeKey`. The
  `IdleExecutor` bridge adds a compensating `lesson_prep` aggregate record, but the
  per-call actual tokens remain misclassified under `generation`, and `PreGenerateLessonTool`
  also records estimated tokens under `lesson_prep` — creating double counting.

## Code analysis (file:line)

- `lib/core/services/llm/model_router.dart:56-64` — `fromFeature('lesson_agent')` is
  in the `generation` group (line 62: `f.contains('lesson_agent')`); returns
  `LlmTaskType.generation`, NOT a prep-category key.
- `lib/features/lessons/services/lesson_agent_service.dart:41` —
  `final taskType = LlmTaskType.fromFeature('lesson_agent')?.name;` resolves to
  `'generation'`.
- `lib/features/lessons/services/lesson_agent_service.dart:43-47` —
  `createTask(feature: 'lesson_agent', taskType: taskType)` stamps `taskType: 'generation'`
  on the `LlmTask`.
- `lib/features/lessons/services/lesson_agent_service.dart:110-115` —
  `_generateLessonBlocks()` calls `_llmService.chat(feature: 'lesson_agent')`.
- `lib/core/services/llm/llm_chat_service.dart:719,852,899,988,1029` —
  each provider method creates a child `LlmTask` with
  `taskType: LlmTaskType.fromFeature(feature)?.name` = `'generation'`.
- `lib/core/services/llm/llm_chat_service.dart:695-702` — `_recordCompletion` records
  actual per-call tokens on `LlmUsageMeter` with `taskType: 'generation'`.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:117-122` —
  creates a separate `LlmTask` with `feature: 'lesson_prep'`, `taskType: 'lesson_prep'`
  (correct, but this is the prep-tool wrapper, not the internal LLM call).
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:142-151` —
  records ESTIMATED tokens under `taskType: 'lesson_prep'`; does not record actual tokens.
- `lib/core/services/llm_agent/idle_executor.dart:304-313` — bridges AGGREGATE tokens
  under `taskType: next.taskType` = `'lesson_prep'`, but the comment (lines 299-302)
  acknowledges per-call tokens remain under sub-feature task types (`generation`).
- `lib/core/services/prep_budget.dart:241-248` — `totalPrepTokens()` reads only
  `PrepCategory.taskTypeKey` buckets; does NOT include `generation`.
- `lib/core/services/prep_budget.dart:259-269` — `totalLiveTokens()` sums all
  task-type buckets NOT in `PrepCategory.taskTypeKey` values; `generation` IS included
  as live, so actual lesson-prep tokens inflate the live count.
- `lib/features/lessons/services/lesson_agent_service.dart:298-335` —
  `generateLessonFromSource()` also uses `feature: 'lesson_agent'` (line 311), so
  source-grounded prep lessons have the same misattribution.
- `lib/features/teaching/services/tutor_service.dart:619-631` —
  `_enqueueNextTopicPrep` correctly stamps `feature`/`taskType: 'lesson_prep'` on the
  `IdleTask`, but the internal `LessonAgentService` call overrides with `feature: 'lesson_agent'`.

## Solidification criteria

After the fix, when a student completes a lesson and `IdleExecutor` runs the next-topic
lesson-preparation task, the actual LLM tokens consumed by `LessonAgentService` are
recorded on the `LlmUsageMeter` under `taskType: 'lesson_prep'` — NOT under `generation`.
`PrepBudgetService.totalLiveTokens()` no longer includes lesson-prep tokens, and
`spendingByCategory()['lesson_prep']` reflects actual spend (not just estimates). The
prep-vs-live ratio is accurate and the `lesson_prep` budget cap is enforced against
real token consumption.

Concretely:
1. `LessonAgentService.generateLesson()` accepts a `feature` parameter (defaulting to
   `'lesson_agent'` for live use via `GenerateLessonBlocksTool`) and a `taskType`
   override. When called from `PreGenerateLessonTool` during prep, the service passes
   `feature: 'lesson_prep'` (or `taskType: 'lesson_prep'`) so that
   `LlmService._recordCompletion` records actual tokens under the prep category instead
   of `generation`. Alternatively, `LlmTaskType.fromFeature` is not consulted for
   prep-context calls — the `taskType` is passed explicitly.
   `generateLessonFromSource()` (lesson_agent_service.dart:298) receives the same fix.
2. `PreGenerateLessonTool` stops recording ESTIMATED-only tokens as the sole prep record;
   instead, actual tokens from the LLM service flow through under the correct
   `taskType: 'lesson_prep'` (the `IdleExecutor` aggregate bridge remains as a fallback).
3. `LlmTaskManagerScreen` shows lesson-prep tasks under the `lesson_prep` category with
   accurate token counts (not `generation` with 0 and `lesson_prep` with estimates).
4. A service test seeds `LlmUsageMeter` with a record from
   `LessonAgentService.generateLesson()` called in prep context (`feature: 'lesson_prep'`)
   and asserts `getTotalTokensPerTaskType()` has the tokens under `'lesson_prep'` — not
   under `'generation'` — and `totalLiveTokens()` excludes them.
