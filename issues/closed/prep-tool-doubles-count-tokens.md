# PrepTools double-count prep tokens: estimated recording + actual recording both land in PrepCategory keys

Status: claimed by builder at 2026-10-20T07:53:33Z
## Vision ref

`docs/vision_next_term.md` §0 (Token principle):
> "preparation of courses must take the **majority of tokens**, not live chat."

`docs/vision_next_term.md` §4.2 (live counters):
> "tokens per category" — the budget layer must report accurate per-category spend.

`docs/vision_next_term.md` §4.4 acceptance #1:
> "With budgets at defaults, a week of simulated off-periods shows prep tokens > live tokens in LlmUsageMeter aggregates (test proves the ratio)."

## Closeness

OPEN — real bug, unguarded by tests.

## Severity

Major — corrupts the prep-vs-live ratio (§0 thesis, §4.4 #1). `totalPrepTokens()` is inflated because the same work is recorded twice on the shared `LlmUsageMeter`.

## Affected area

- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart` — records *estimated* tokens under `taskType: 'pdf_ingestion'` (line ~147-156) AND the internal `LlmService.chat(feature: 'pdf_ingestion')` records *actual* tokens under `taskType: 'background'` (via `fromFeature`).
- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart` — same pattern: estimated under `'question_variants'` + actual under `'background'`.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart` — same pattern: estimated under `'lesson_prep'` + actual under `'background'`.
- `lib/core/services/llm/llm_chat_service.dart` — `_recordCompletion` derives `taskType` from `LlmTaskType.fromFeature(feature)?.name`, which maps all prep features to `'background'`. No caller-side override exists.
- `lib/core/services/prep_budget.dart` — `totalPrepTokens()` sums all `PrepCategory.taskTypeKey` values (including `'background'`), so both the estimated and actual records are counted.
- `lib/core/services/llm_usage_meter.dart` — `recordUsage` accepts a `taskType` parameter; the meter itself is correct, the callers are not.
- `test/features/mentor/services/tools/*_tool_test.dart` — `FakeLlmService` stubs never call `_recordCompletion`, so the double-count is invisible in tests.

## Description

The three PrepTools (`IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`) each record **estimated** token usage on the `LlmUsageMeter` at the end of `execute()`, using their `prepCategory.taskTypeKey` as the `taskType` (e.g. `'pdf_ingestion'`, `'question_variants'`, `'lesson_prep'`).

Simultaneously, each PrepTool internally calls `LlmService.chat(feature: <prepCategory.taskTypeKey>)`, which in `_recordCompletion` derives `taskType` via `LlmTaskType.fromFeature(feature)`. The `fromFeature` mapping (model_router.dart:66-72) sends all prep features (`pdf_ingestion`, `question_variants`, `lesson_prep`, `embeddings`, `mastery_refresh`) to `LlmTaskType.background`, so the **actual** tokens are recorded under `taskType: 'background'`.

Both `'pdf_ingestion'` and `'background'` are `PrepCategory.taskTypeKey` values. `PrepBudgetService.totalPrepTokens()` sums all PrepCategory keys from the meter, so:

```
totalPrepTokens() = estimated_pdf_ingestion (from PrepTool)
                  + actual_pdf_ingestion (from LlmService, misattributed as 'background')
                  + estimated_question_variants
                  + actual_question_variants (misattributed as 'background')
                  + ...
                  + background (IdleExecutor aggregate tasks / other background prep)
```

The actual tokens are counted BOTH under their specific category key (as estimates) AND under `'background'` (as actuals). `totalPrepTokens()` is inflated, and the prep-vs-live ratio is corrupted.

Additionally, per-category spending counters are wrong: `spendingByCategory()['pdf_ingestion']` shows the *estimate*, not the *actual*, while the actuals for PDF ingestion, question variants, and lesson prep all pile into the `'background'` bucket.

## Student impact

A student opening the token-economy portal (LLM Task Manager screen) sees inflated prep token totals and an incorrect prep-vs-live ratio. Per-category budget counters are misleading: `'pdf_ingestion'` shows the 12 000-token estimate even if the real call cost only 8 300 tokens, while `'background'` silently absorbs all real prep spend. The §0 thesis test ("prep dominates live") is numerically correct only because both sides are inflated.

## Steps to reproduce (conceptual)

1. Create an `LlmUsageMeter` and `PrepBudgetService`.
2. Simulate `IngestPdfToKbTool.execute()` calling `LlmService.chat(feature: 'pdf_ingestion')`:
   - The PrepTool records estimated tokens (10 000 + 2 000 = 12 000) under `taskType: 'pdf_ingestion'`.
   - `LlmService._recordCompletion` records actual tokens (e.g. 8 300) under `taskType: 'background'`.
3. `totalPrepTokens()` returns 12 000 + 8 300 = 20 300 for a single call that only consumed 8 300 actual tokens.

## Expected per vision vs Actual

- **Expected:** `LlmService.chat()` records actual tokens under the prep tool's specific category key (e.g. `'pdf_ingestion'`), not under `'background'`. The PrepTool does NOT record a separate estimated entry. `totalPrepTokens()` = actual tokens only; `spendingByCategory()['pdf_ingestion']` = actual tokens spent on PDF ingestion.
- **Actual:** `LlmService.chat()` records actual tokens under `'background'` (via `fromFeature`). The PrepTool separately records estimated tokens under `'pdf_ingestion'`. Both are PrepCategory keys → both counted by `totalPrepTokens()` → double-counting.

## Solidification criteria

1. `LlmService.chat()` and `LlmService.chatStream()` accept an optional `String? taskType` override parameter, threaded through `_callWithFallback` / `_streamWithFallback` / `_callOpenRouter` / `_callOllama` / `_callOpenAI` / `_streamOpenRouter` / `_streamOllama` / `_streamOpenAI` / `_trackUsage` / `_recordCompletion`. When provided, `_recordCompletion` uses `taskType` directly instead of `LlmTaskType.fromFeature(feature)?.name`.
2. The three PrepTools pass `taskType: prepCategory.taskTypeKey` to their internal `chat()` / `generateLesson()` / `generateVariants()` calls and **remove** their separate estimated `_usageMeter?.recordUsage(...)` calls.
3. `LessonAgentService.generateLesson()` and `QuestionVariantService.generateVariants()` accept and forward a `String? taskType` parameter to `LlmService.chat()`.
4. A test verifies that a single `IngestPdfToKbTool.execute()` (or simulated `chat()` call with `taskType: 'pdf_ingestion'`) records tokens exactly once under `'pdf_ingestion'` and zero under `'background'` for that call, and that `totalPrepTokens()` equals the actual tokens (no double-count).
5. The existing `prep_budget_test.dart` thesis tests continue to pass (the prep > live ratio holds).
