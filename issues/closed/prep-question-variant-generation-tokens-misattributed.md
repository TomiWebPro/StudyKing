# Question-variant generation LLM tokens misclassified as live `generation` — leaks prep tokens into live bucket

Status: claimed by tomi at 2026-10-20T04:35:29Z
## Vision ref

`docs/vision_next_term.md` §0 (Thesis):
> "**Token principle:** preparation of courses must take the **majority of
> tokens**, not live chat. Students must be able to see and steer where
> tokens go."

`docs/vision_next_term.md` §4.1 (Principle):
> Prep tasks (all LLM-backed, all off-period via `IdleExecutor` or equivalent
> background queue):
> - Question-bank expansion (variants per `docs/question_variant_pipeline.md`,
>   difficulty tags, markschemes, validation).

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> Per-category toggles + token caps (e.g. PDF→KB: 40%, Q-bank: 30%, lesson prep: 20%,
> embeddings: 10%)… Live counters: tokens + est. cost per category (extend
> `LlmUsageMeter` / `LlmTaskManager` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume.

`docs/vision_next_term.md` §4.4 (Acceptance criteria #4):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens >
> live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like
> portal to view actively running inferencing task and for what purpose."

## Closeness: DRIFTING

The question-variant prep pipeline is partially wired: `EnqueueQuestionVariantsTool`
(enqueue_question_variants_tool.dart) correctly records ESTIMATED tokens under
`PrepCategory.questionVariants.taskTypeKey` = `'question_variants'`, and the tool
itself uses `feature: 'question_variants'` which `LlmTaskType.fromFeature` maps to
`LlmTaskType.background` (the prep bucket, prep_budget.dart:33-34). The
`PrepBudgetService` infrastructure (`totalLiveTokens()`, `spendingByCategory()`,
`totalPrepTokens()`) is all present and working. The `fromFeature` prep-category
case for `question_variants` exists (model_router.dart:84-90).

However, the **actual** LLM call inside `QuestionVariantService.generateVariants()`
uses `feature: 'question_variant_generation'` (question_variant_service.dart:77),
and `LlmTaskType.fromFeature('question_variant_generation')` returns
`LlmTaskType.generation` (a **live** task type) because the substring
`'variant_generation'` matches the first `generation` group check at
model_router.dart:57 BEFORE reaching the prep-category check at model_router.dart:85.
The `LlmChatService._recordCompletion` method (llm_chat_service.dart:695-702)
records the actual per-call tokens on the `LlmUsageMeter` with
`taskType: LlmTaskType.fromFeature('question_variant_generation')?.name` — i.e.
`"generation"`, a live task type. Since `'generation'` is not a
`PrepCategory.taskTypeKey` (`pdf_ingestion`, `question_variants`, `lesson_prep`,
`embeddings`, `background`), `PrepBudgetService.totalLiveTokens()` counts these
tokens as live. Actual question-variant prep tokens are hidden under the live
`generation` bucket, inflating `totalLiveTokens()` and corrupting the "prep > live"
ratio that §4.4 demands.

The `fromFeature` test (model_router_test.dart:218-230) tests
`'question_variants' → background` but never tests `'question_variant_generation'`
(the actual production feature string) — a false-green that misses the
substring-ordering bug. This is the `variant_generation` substring at model_router.dart:57
matching before the `question_variants` check at model_router.dart:85, and
`'question_variant_generation'` does not even contain `'question_variants'`
(plural) so the second check would not help either.

This gap is distinct from:
- The open issue `prep-lesson-prep-tokens-misattributed-as-live.md` (covers
  `lesson_agent → generation`).
- The closed issue `prep-pipeline-internal-llm-calls-unattributed.md` (covers
  `ContentPipeline` internal LLM calls: `content_classification`,
  `syllabus_topic_extraction`, `content_summarization`, `question_generation`).

## Severity

Major — the core token-economy thesis (§4: prep dominates tokens, student steers
spend per category) is corrupted for question-variant generation. Actual
question-variant prep tokens are counted as live `generation` tokens, inflating
`totalLiveTokens()` and hiding real prep spend. The "prep > live" ratio
(§4.4 acceptance criteria #4) cannot pass while this misattribution exists, and
the student's Q-bank budget cap (§4.2: "Q-bank: 30%") is enforced against
ESTIMATED tokens only, not actual consumption.

## Affected area

- `lib/core/services/llm/model_router.dart:56-63` — `fromFeature('question_variant_generation')`
  matches `'variant_generation'` (line 57) → returns `LlmTaskType.generation`
  (live), NOT `LlmTaskType.background` (prep). The `question_variants` →
  `background` case at line 84-90 is never reached for this string.
- `lib/features/questions/services/question_variant_service.dart:77` — the actual
  LLM call uses `feature: 'question_variant_generation'`, the string that
  `fromFeature` misclassifies.
- `lib/core/services/llm/llm_chat_service.dart:695-702` — `_recordCompletion`
  records actual per-call tokens on `LlmUsageMeter` with
  `taskType: LlmTaskType.fromFeature('question_variant_generation')?.name` =
  `'generation'` (live).
- `lib/core/services/llm/llm_chat_service.dart:719` — `createTask` stamps
  `taskType: 'generation'` on the child `LlmTask` for the same call.
- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart:129-133` —
  the prep-tool wrapper correctly uses `feature: 'question_variants'` → background,
  but this is the estimated-only path; the actual LLM call in the service layer
  leaks.
- `lib/core/services/prep_budget.dart:259-269` — `totalLiveTokens()` sums all
  task-type buckets NOT in `PrepCategory.taskTypeKey` values; `'generation'` IS
  included as live, so question-variant actual tokens inflate the live count.
- `lib/core/services/prep_budget.dart:241-248` — `totalPrepTokens()` reads only
  `PrepCategory.taskTypeKey` buckets; does NOT include `generation`, so
  question-variant actuals are excluded from prep entirely.
- `test/core/services/llm/model_router_test.dart:218-230` — tests
  `'question_variants' → background` but does NOT test
  `'question_variant_generation'` (the actual production feature string),
  producing a false-green gap.

## Description

1. `EnqueueQuestionVariantsTool.execute()` (enqueue_question_variants_tool.dart)
   is the prep-tool wrapper for question-variant generation. It correctly records
   ESTIMATED tokens under `PrepCategory.questionVariants.taskTypeKey` =
   `'question_variants'` (enqueue_question_variants_tool.dart:142-160) and uses
   `feature: 'question_variants'` for its task ID (line 130).

2. Inside the tool, `_generateVariants()` delegates to
   `QuestionVariantService.generateVariants()` (question_variant_service.dart:60-99),
   which calls `_llmService.chat(feature: 'question_variant_generation', ...)`
   (question_variant_service.dart:77).

3. `LlmChatService.chat()` → `_callOpenRouter()` creates a child `LlmTask` with
   `taskType: LlmTaskType.fromFeature('question_variant_generation')?.name`
   (llm_chat_service.dart:719). `fromFeature('question_variant_generation')`
   evaluates:
   - Line 56: `f.contains('question_generation')` → false
   - Line 57: `f.contains('variant_generation')` → **true** → returns
     `LlmTaskType.generation` (live)
   - Line 85: `f.contains('question_variants')` → **false** (the string has
     `question_variant` singular, not `question_variants` plural) — never reached.

4. When the LLM call completes, `_recordCompletion` (llm_chat_service.dart:695-702)
   records ACTUAL tokens on the `LlmUsageMeter` with
   `taskType: 'generation'` (live).

Result on the `LlmUsageMeter`:
- **Actual per-call tokens** for question-variant generation: `taskType: 'generation'`
  (live) — from step 3-4.
- **Estimated tokens** for question-variant generation: `taskType: 'question_variants'`
  (prep) — from the tool wrapper (step 1).

`PrepBudgetService.totalLiveTokens()` (prep_budget.dart:259-269) sums all
task-type buckets that are NOT in `PrepCategory.taskTypeKey` values. Since
`'generation'` is not a prep category key, **the actual question-variant tokens are
counted as live** — inflating `totalLiveTokens()` and corrupting the
"prep > live" ratio (§4.4 acceptance criteria #4). Meanwhile
`PrepBudgetService.spendingByCategory()['questionVariants']` only reflects
estimated tokens, not actual consumption, so the Q-bank budget cap (§4.2:
"Q-bank: 30%") is enforced against estimates — not real spend.

## Student impact

A student enables "Prepare while I'm away" with default caps (Q-bank: 30% of
500 000 tokens = 150 000). After enqueuing question-variant generation via the
mentor's `EnqueueQuestionVariantsTool`, the actual LLM tokens consumed by
`QuestionVariantService.generateVariants()` are recorded under `taskType:
'generation'` (live) on the `LlmUsageMeter`. The student opens Settings → LLM Task
Manager and sees a large `generation` bucket but no corresponding
`question_variants` spend — because only the estimated tokens are in the
`question_variants` bucket. The "prep dominates tokens" ratio (§0/§4.4) is
corrupted: live tokens are inflated by actual question-variant prep, and the
Q-bank budget bar shows only estimates. The student cannot accurately verify or
steer their Q-bank spend because actual consumption is hidden under `generation`.

## Steps to reproduce (real student journey)

1. Student configures an API key and model in Settings.
2. Student asks the mentor to generate question variants, or
   `EnqueueQuestionVariantsTool` runs during an off-period idle task
   (enqueue_question_variants_tool.dart:126).
3. The tool calls `QuestionVariantService.generateVariants()` which calls
   `_llmService.chat(feature: 'question_variant_generation', ...)`
   (question_variant_service.dart:77).
4. `_recordCompletion` records actual tokens with
   `taskType: LlmTaskType.fromFeature('question_variant_generation')?.name` =
   `'generation'` (llm_chat_service.dart:701).
5. The tool wrapper records ESTIMATED tokens with `taskType: 'question_variants'`
   (enqueue_question_variants_tool.dart:142-160).
6. `PrepBudgetService.totalLiveTokens()` includes the `generation` bucket — which
   now contains actual question-variant prep tokens. The prep-vs-live ratio shows
   inflated live tokens and a `question_variants` prep bucket that only has
   estimates.

## Expected per vision vs Actual in code

- **Expected (vision §4.1/§4.4):** All LLM tokens consumed during question-variant
  generation (via `EnqueueQuestionVariantsTool` → `QuestionVariantService.generateVariants()`)
  are attributed to the `question_variants` prep category in
  `LlmUsageMeter.getTotalTokensPerTaskType()`, so
  `PrepBudgetService.spendingByCategory()['questionVariants']` reflects real
  actual spend and `totalLiveTokens()` excludes question-variant tokens. The
  student can steer Q-bank (question-variant) spend with an accurate cap and
  verify the "prep > live" ratio.
- **Actual:** `QuestionVariantService.generateVariants()` calls
  `_llmService.chat(feature: 'question_variant_generation')`
  (question_variant_service.dart:77), and
  `LlmTaskType.fromFeature('question_variant_generation')` returns
  `LlmTaskType.generation` (model_router.dart:57). Actual question-variant tokens
  are recorded under `taskType: 'generation'` (a live category) by
  `_recordCompletion` (llm_chat_service.dart:701).
  `PrepBudgetService.totalLiveTokens()` includes these tokens as live because
  `'generation'` is not a `PrepCategory.taskTypeKey`. The
  `EnqueueQuestionVariantsTool` wrapper records only estimated tokens under
  `'question_variants'`, so the prep bucket never sees the actuals.

## Code analysis (file:line)

- `lib/core/services/llm/model_router.dart:56-63` — `fromFeature('question_variant_generation')`
  matches `'variant_generation'` (line 57: `f.contains('variant_generation')`)
  → returns `LlmTaskType.generation` (live), NOT `LlmTaskType.background` (prep).
  The `question_variants` → `background` case (line 84-90) is never reached for
  this string, because it returns at line 63.
- `lib/features/questions/services/question_variant_service.dart:77` —
  `feature: 'question_variant_generation'` is the actual LLM call feature string;
  it is the one that `fromFeature` misclassifies.
- `lib/core/services/llm/llm_chat_service.dart:719` —
  `createTask(feature: feature, taskType: LlmTaskType.fromFeature(feature)?.name)`
  stamps `taskType: 'generation'` on the child `LlmTask`.
- `lib/core/services/llm/llm_chat_service.dart:695-702` —
  `_recordCompletion` records actual per-call tokens on `LlmUsageMeter` with
  `taskType: 'generation'`.
- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart:129-160` —
  the tool wrapper correctly uses `feature: 'question_variants'` → background,
  recording ESTIMATED tokens under `taskType: 'question_variants'`
  (prepCategory.taskTypeKey). The disconnect is that the service-layer LLM call
  uses a different feature string (`'question_variant_generation'`) that
  `fromFeature` misclassifies as `generation`.
- `lib/core/services/prep_budget.dart:227,241-248` —
  `spendingByCategory()` reads only `PrepCategory.taskTypeKey` buckets;
  `'generation'` is not one of them, so question-variant actuals are excluded
  from prep spend.
- `lib/core/services/prep_budget.dart:259-269` —
  `totalLiveTokens()` sums all task-type buckets NOT in `PrepCategory.taskTypeKey`
  values; `'generation'` IS included as live, so actual question-variant tokens
  inflate the live count.
- `test/core/services/llm/model_router_test.dart:218-230` — tests
  `'question_variants' → background` (line 226) but does NOT test
  `'question_variant_generation'` (the actual production feature string at
  question_variant_service.dart:77), producing a false-green gap.

## Solidification criteria

After the fix, when `EnqueueQuestionVariantsTool` runs during an off-period
idle task and `QuestionVariantService.generateVariants()` calls
`_llmService.chat(feature: ...)`, the actual LLM tokens consumed are recorded
on the `LlmUsageMeter` under `taskType: 'question_variants'` (or another
prep-category key) — NOT under `'generation'`.
`PrepBudgetService.totalLiveTokens()` no longer includes question-variant
actual tokens, and `spendingByCategory()['questionVariants']` reflects actual
spend (not just estimates). The `question_variants` budget cap (§4.2: "Q-bank: 30%")
is enforced against real token consumption.

Concretely:
1. Align the feature string: either `QuestionVariantService.generateVariants()`
   uses `feature: 'question_variants'` (matching the prep-tool wrapper and the
   `fromFeature` prep-category case), OR `fromFeature` is made aware of
   `'question_variant_generation'` and maps it to `LlmTaskType.background`.
   The former is preferred for consistency (the tool and service should agree on
   the feature namespace).
2. `model_router_test.dart` adds a test asserting
   `fromFeature('question_variant_generation') == LlmTaskType.background`,
   closing the false-green.
3. A service-level test seeds `LlmUsageMeter` with a record from
   `QuestionVariantService.generateVariants()` and asserts
   `getTotalTokensPerTaskType()` has the tokens under `'question_variants'` — not
   under `'generation'` — and `totalLiveTokens()` excludes them.
