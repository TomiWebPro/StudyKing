# No test proving prep tokens > live tokens — token-economy thesis unverified

Status: claimed by sk-prep-heavy at 2026-10-17T10:34:02Z (took over from sk-prep-heavy, stale)
## Vision ref

`docs/vision_next_term.md` §4.4 (Acceptance criteria):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens >
> live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

`docs/vision_next_term.md` §0 (Thesis):
> "Token principle: preparation of courses must take the majority of tokens, not
> live chat. Students must be able to see and steer where tokens go."

## Closeness: MISSING

The prep-budget enforcement primitive was committed in `prep_budget.dart` (154
lines) with a comprehensive unit test in `test/core/services/prep_budget_test.dart`
(202 lines) covering caps, remaining, canSpend, spending/cost aggregates and
category isolation. However, **no test simulates off-period prep vs. live
token spend and proves the prep > live ratio**.

The thesis ("preparation dominates tokens") is the foundational claim of the
entire next-term vision, yet there is no test asserting it. The committed
`prep_budget_test.dart` tests budget *enforcement* (caps, remaining) but never
simulates the off-period prep queue nor compares prep-token aggregates against
live-token aggregates.

We are getting closer (the enforcement primitive is solid), but the core
validation that the token economy actually works — that off-period prep
consumes more tokens than live chat — is completely untested.

## Severity

Major — the central thesis of the next-term vision (prep dominates tokens) has
no test asserting it. If prep never exceeds live tokens, the entire budget model
is pointless.

## Affected area

`test/core/services/prep_budget_test.dart` — tests enforcement (caps, remaining,
canSpend, spending/cost mapping) but contains no simulation of off-period prep
vs. live token spend.
`lib/core/services/llm_usage_meter.dart` — `getTotalTokensPerTaskType()` and
`getTotalTokensPerFeature()` exist but no test asserts prep > live.
`lib/core/services/llm_task_manager.dart` — task tracking exists but no test
simulates a week of off-period work.

## Student impact

A student relies on "preparation dominates tokens" so that their study time is
rich with pre-built material. If prep tokens never exceed live tokens (e.g.
because the off-period queue is broken), the student gets thin, unprepared
lessons. There is no test to catch this regression.

## Steps to reproduce

1. Read `test/core/services/prep_budget_test.dart`.
2. Search for any test that records both prep-category tokens (e.g.
   `pdf_ingestion`, `question_variants`, `lesson_prep`) AND live-category tokens
   (e.g. `teaching`, `mentor`) and asserts prep > live.
3. Observe: no such test exists. All tests only verify cap enforcement with
   hand-set spend maps, never a simulated off-period vs. live comparison.

## Expected per vision vs Actual

- **Expected:** A test simulates a week of off-period prep work — recording
  tokens for prep categories (PDF ingestion, question variants, lesson prep,
  embeddings, background) — and live chat tokens (teaching, mentor) — and
  asserts that total prep tokens exceed total live tokens in
  `LlmUsageMeter` aggregates.
- **Actual:** `prep_budget_test.dart` tests cap enforcement and category
  isolation only. No simulation of off-period vs. live token spend exists. The
  ratio of prep > live is never asserted.

## Code analysis

- `test/core/services/prep_budget_test.dart:112-201` — `PrepBudgetService` tests
  verify `remainingFor`, `canSpend`, `spendingByCategory`, `costByCategory`
  but never simulate prep vs. live token spend.
- `lib/core/services/llm_usage_meter.dart` — `getTotalTokensPerTaskType()`
  (used by `spendingByCategory`) and `getTotalTokensPerFeature()` both exist but
  no test aggregates them into a prep > live ratio assertion.
- `lib/core/services/llm_task_manager.dart` — no `getTokensByType` or
  `getTotalPrepTokens` method that the test could call.

## Solidification criteria

A test in `test/core/services/prep_budget_test.dart` (or
`test/integration/agentic_e2e/`) records simulated prep tokens (≥4 categories)
and live tokens (teaching + mentor) into `LlmUsageMeter`, then asserts
`totalPrepTokens > totalLiveTokens`. The test simulates a week of off-period
activity with default budgets and proves the ratio programmatically.
