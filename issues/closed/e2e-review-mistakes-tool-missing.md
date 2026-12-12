# No `review_mistakes` agent tool — mentor cannot invoke conversational mistake review

Status: claimed by sk-vision-solidifier at 2026-10-18T01:59:59Z (took over from sk-review-solidifier, stale)
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

`docs/vision_next_term.md` §3.2 (Scenario coverage bar):
> "Every FAIL/PARTIAL maps to one issues/open/*.md."

Dry-run-test scenario `scenario_practice_mistake_review.md` Step 2 (PARTIAL):
> "The tutor should show the markscheme explanation and a link to the concept it tested."

Dry-run-test scenario `scenario_practice_review_adaptive.md` Step 3 (PARTIAL):
> "The system should show a breakdown of wrong answers, the underlying concept, and link to a remediation lesson or question variants."

## Closeness: MISSING

The mentor `AgentLoop` has 17 registered tools (see `registeredToolNames` in `fakes.dart:128-148`) but
**no `review_mistakes` tool** is among them. After a practice session, the mentor cannot invoke a
conversational mistake review — it can only point to `get_lesson_history` (past lessons) and
`create_practice_session` (new remediation). There is no agent tool that surfaces the specific
wrong answers from the most recent session, their markscheme explanations, and the underlying
concept, for the mentor to say "Let's look at question 3 — you missed the concept of X because…"

## Severity

Medium — the mentor cannot close the explanation–remediation loop conversationally; the student
must navigate to a separate UI (or replay the session) instead of staying in the mentor dialogue.

## Affected area

- `lib/core/providers/llm_agent_providers.dart` — `llmAgentToolsProvider` (17 tools; `review_mistakes` absent)
- `test/integration/agentic_e2e/fakes.dart` — `registeredToolNames` (17 entries; `review_mistakes` absent)
- `test/integration/agentic_e2e/scenario_validation_test.dart` — lines 659–665 and 1190–1196 audit `review_mistakes -> MISSING`

## Student impact

A student finishes a practice session, tells the mentor "I got 3 questions wrong — walk me through
my mistakes," and the mentor has no tool to retrieve and narrate those specific wrong answers.
The student is redirected to generic remediation (schedule a lesson / enqueue variants) instead of
a targeted review.

## Steps to reproduce

1. Complete a practice session with incorrect answers (markscheme explanations exist in
   `markscheme_model.dart`).
2. Ask the mentor: "Show me my mistakes and explain what concept each tested."
3. Observe: the mentor cannot call a `review_mistakes` tool (it is not registered). It can only
   offer `create_practice_session` or `schedule_lesson` — it cannot surface the actual wrong
   answers from the recent session.

## Expected per vision vs Actual

- **Expected:** A registered `ReviewMistakesTool` that returns the wrong answers from the most
  recent practice session with their markscheme explanations and linked concept, so the mentor
  can narrate the review conversationally.
- **Actual:** `registeredToolNames` in `fakes.dart:128-148` does not include `review_mistakes`;
  `scenario_validation_test.dart:659-665` asserts `review_mistakes -> MISSING`.

## Code analysis (file:line)

- `lib/core/providers/llm_agent_providers.dart` — `llmAgentToolsProvider` lists 17 tools; no
  review-mistakes entry (contrast with `wellbeing_adjust_schedule` registered at line ~112).
- `test/integration/agentic_e2e/fakes.dart:128-148` — `registeredToolNames` constant: 17 entries,
  `review_mistakes` absent.
- `test/integration/agentic_e2e/scenario_validation_test.dart:659-665` — test
  `'Tool/context audit: review_mistakes tool is MISSING'` asserts `audit` contains
  `'review_mistakes -> MISSING'` and `'1 tool(s) missing'`.
- `test/integration/agentic_e2e/scenario_validation_test.dart:1190-1196` — duplicate assertion
  in the `practice-mistake-review` scenario group.
- `dry-run-test/scenario_practice_mistake_review.md:33` — tool audit table: `review_mistakes` MISSING.
- `dry-run-test/scenario_practice_review_adaptive.md:33` — tool audit table: `review_mistakes` MISSING.

## Solidification criteria

A `ReviewMistakesTool` exists, is registered in `llmAgentToolsProvider`, appears in
`registeredToolNames`, and `scenario_validation_test.dart` assertions for
`review_mistakes -> MISSING` are updated to `review_mistakes -> FOUND`. A unit test at
`test/features/mentor/services/tools/review_mistakes_tool_test.dart` verifies it returns the
wrong answers from a recent session with markscheme explanations and concept links.
