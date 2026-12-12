# PrepBudgetService.costByCategory attributes 'unknown' task-type cost to every prep category

Status: claimed by builder at 2026-10-20T17:05:16Z
## Vision ref

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category (extend `LlmUsageMeter` /
> `LlmTaskManager` + `LlmTaskManagerScreen`), over-budget warnings, pause/resume."

`docs/vision_next_term.md` §4.4 (Acceptance criteria #1):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens >
> live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

## Closeness: FRAGILE

`PrepBudgetService.spendingByCategory()` correctly returns `byType[category.taskTypeKey] ?? 0` —
unrecognised task types in the meter are ignored, exactly as its doc comment states
("Unrecognised task types in the meter are ignored"). However, the sibling
`costByCategory()` method at `prep_budget.dart:275` uses
`byType[category.taskTypeKey] ?? byType['unknown'] ?? 0.0` — it falls back to the
**total cost of every `unknown`-taskType record** for *each* category that lacks a
specific spend entry.

When the meter contains any record whose `taskType` is `null` (recorded under
`'unknown'` by `LlmUsageMeter.getTotalCostPerTaskType()`), every prep category that has
no spend in its own key is attributed that same `unknown` cost. A student who has done
some live chat (recorded as `unknown` because `LlmTaskType.fromFeature` returned null
for the feature string) will see a non-zero cost displayed in **every** prep budget row
in Settings, even categories where zero prep work was performed. The sum of
`costByCategory()` values also exceeds the real total prep cost because the `unknown`
cost is counted once per missing category.

The existing unit test (`prep_budget_test.dart:187`) only covers the case with no
`unknown` records, so the fallback is never exercised and the test gives a false green.

## Severity

Medium — the live cost counters shown in Settings → Preparation budget are incorrect
whenever any LLM usage is unclassified, undermining the §4.2 "est. cost per category"
transparency promise and potentially confusing budget-gate decisions.

## Affected area

- `lib/core/services/prep_budget.dart:271-278` — `costByCategory()` uses
  `?? byType['unknown'] ?? 0.0` fallback, inconsistent with `spendingByCategory()`
  which uses `?? 0`.
- `lib/core/services/llm_usage_meter.dart:202-208` — `getTotalCostPerTaskType()`
  groups null-`taskType` records under `'unknown'`.
- `lib/features/settings/presentation/settings_screen.dart:2155` — reads
  `service.costByCategory()` and displays `cost > 0` per category via
  `_PrepCategoryRow`, so the inflated costs surface to the student.
- `test/core/services/prep_budget_test.dart:187-201` — `costByCategory` test does
  not include an `unknown`/`null`-taskType record, so the fallback is untested.

## Student impact

A student has done several live tutoring sessions (some recorded with `taskType: null`
because the feature string was not classifiable by `LlmTaskType.fromFeature`) and then
opens Settings → Preparation budget to check prep costs. Every category row — PDF→KB,
Q-bank, lesson prep, embeddings, background — shows the same non-zero cost derived from
the `unknown` bucket, even though no prep work was done in any of those categories. The
student cannot trust the per-category cost display and may misjudge which category is
burning their API budget.

## Steps to reproduce

1. The `LlmUsageMeter` contains records with `taskType: null` (e.g. from a live chat
   whose feature string `LlmTaskType.fromFeature` could not classify).
2. `PrepBudgetService.costByCategory()` is called.
3. Every `PrepCategory` whose `taskTypeKey` is absent from the meter's per-type cost
   map is assigned `byType['unknown']` instead of `0.0`.
4. The Settings → Preparation budget page shows a non-zero cost in each affected
   category row.

## Expected per vision vs Actual

- **Expected:** `costByCategory()` returns `0.0` for any category with no spend in its
  own key, exactly as `spendingByCategory()` does. Unrecognised/unknown records are
  ignored (they are live, not prep).
- **Actual:** `costByCategory()` returns the `unknown`-bucket total cost for every
  category lacking a specific key, inflating displayed costs and producing a
  category-cost sum that exceeds the true prep cost.

## Code analysis (file:line)

- `lib/core/services/prep_budget.dart:275` —
  `out[category] = byType[category.taskTypeKey] ?? byType['unknown'] ?? 0.0;`
- `lib/core/services/prep_budget.dart:231` — contrast with
  `out[category] = byType[category.taskTypeKey] ?? 0;` in `spendingByCategory()`.
- `lib/core/services/llm_usage_meter.dart:202-208` — `getTotalCostPerTaskType()`
  records null-`taskType` entries under `'unknown'`.
- `lib/core/services/llm_usage_meter.dart:212-218` — `getTotalTokensPerTaskType()`
  does the same for tokens; `spendingByCategory()` correctly ignores these.
- `lib/features/settings/presentation/settings_screen.dart:2155` and `:2174` —
  `costs[category] ?? 0.0` is displayed per row; `cost > 0` gates the cost column.
- `test/core/services/prep_budget_test.dart:187-201` — test records only an
  `embeddings` entry; no `unknown` entry is present, so the fallback is never
  triggered.

## Solidification criteria

A student with `unknown`-taskType records in the meter sees **0.0 cost** for every prep
category that has no spend in its own key in the Settings → Preparation budget page,
matching the token counters (`spendingByCategory`). Concretely:

1. `PrepBudgetService.costByCategory()` returns `byType[category.taskTypeKey] ?? 0.0`,
   removing the `?? byType['unknown']` fallback, making it consistent with
   `spendingByCategory()` and its doc comment ("Unrecognised task types in the meter
   are ignored").
2. A unit test adds a record with `taskType: null` (cost > 0) plus a record with
   `taskType: 'pdf_ingestion'` (cost > 0). `costByCategory()` returns the
   `pdf_ingestion` cost for `PrepCategory.pdfIngestion` and `0.0` for all other
   categories — the `unknown` cost is NOT attributed to any prep category.
3. `flutter analyze` clean on touched files; `flutter test` on
   `test/core/services/prep_budget_test.dart` passes.
