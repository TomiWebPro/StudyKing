# Mentor context does not inject readiness scores or past session accuracy — practice adaptation is blind

Status: claimed by sk-solidifier at 2026-10-18T05:45:50Z (took over from sk-solidifier, stale)
## Vision ref

`agent_must_read.md` §83 (adaptive practice and mastery):
> "the system should continuously test understanding, focus on weak areas, revisit old content
> intelligently, and optimize for retention and mastery rather than simple completion."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects (gap →
> context-enrichment issue)."

Dry-run-test `scenario_practice_review_adaptive.md` (Tool/context audit):
> "Readiness scores per topic — PARTIAL. `readiness_scorer.dart` — used in
> `CreatePracticeSessionTool` but not injected into mentor context prompt."
> "Past session results (mistakes, time spent) — NO. `session_repository.dart` has session
> data but mentor context builder does not inject past session accuracy."

## Closeness: MISSING

`MentorContextBuilder.buildContextPrompt()` injects **weak topics** (from
`_masteryService.getWeakTopics()`, lines 222-227) and **today's session count** (lines 268-278).
But it does **not inject readiness scores** from `ReadinessScorer` — the same scorer used by
`CreatePracticeSessionTool` to pick question difficulty. The mentor LLM cannot see the
readiness state that the practice session tool uses, so it cannot reason about "you're ready
for X but not Y" or "your readiness on this topic declined." Additionally, **past session
accuracy** (not just today's session count) is not injected — the LLM cannot see historical
performance trends to contextualize the student's current question.

## Severity

Medium — the mentor cannot conduct readiness-aware practice adaptation. The mentor recommends
remediation or next steps without seeing the readiness scores that drive actual difficulty
selection, potentially suggesting sessions that are too easy or too hard.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart` — `buildContextPrompt()` (lines 86-306)
  injects weak topics but does not query `ReadinessScorer`.
- `lib/features/practice/services/readiness_scorer.dart` — `ReadinessScorer.scoreQuestions()`
  (line 116) computes per-question readiness but is only called inside
  `CreatePracticeSessionTool.execute()`, not by the context builder.
- `lib/core/data/repositories/session_repository.dart` — has historical session data but the
  context builder does not inject past session accuracy trends.

## Description

- `MentorContextBuilder.buildContextPrompt()` lines 222-227: weak topics block injects
  `topic.topicId` + `formatPercent(topic.accuracy * 100)` — this is raw accuracy from
  `MasteryState`, not the **readiness score** computed by `ReadinessScorer`.
- `ReadinessScorer` (`readiness_scorer.dart:33`) computes a `score` (double, line 21) that
  incorporates topic mastery, question mastery, time since last attempt, and difficulty —
  a richer signal than raw accuracy. `CreatePracticeSessionTool` (`create_practice_session_tool.dart`)
  calls `scorer.scoreQuestions()` (line 116) to pick difficulty, but the context builder
  never imports or queries the scorer.
- No `_loadReadinessScores()` or `_injectReadinessContext()` method exists in
  `MentorContextBuilder`. The `_scorer` dependency is not even passed to the context builder
  constructor.
- Lines 268-278: injects today's session count and late-night count, but no historical
  accuracy trend (e.g. "last 3 sessions: 65%, 72%, 48% on topic X").

## Student impact

A student says, "I keep struggling with equilibrium problems." The mentor's context shows
"weak topic: Chemical Equilibrium (20%)" but cannot see the readiness score (which factors in
recency, difficulty, and variant history) or the recent accuracy trend. The mentor might
suggest a new practice session when the readiness score indicates the student isn't ready, or
skip remediation when the trend shows improvement. Without readiness context, the mentor's
adaptation is coarser than the system's actual adaptive signals.

## Steps to reproduce

1. Student completes multiple practice sessions on a topic with declining accuracy.
2. In mentor chat, ask: "Why am I struggling with equilibrium? Should I review or practice more?"
3. Observe: `MentorContextBuilder.buildContextPrompt()` injects weak-topic accuracy
   (`mentor_context_builder.dart:222-227`) but no readiness score from `ReadinessScorer` and no
   past-session accuracy trend. The mentor cannot reference the readiness scorer's output.

## Expected per vision vs Actual

- **Expected:** The context builder queries `ReadinessScorer` for per-topic readiness scores
  and injects "Ready topics: X (0.85), Y (0.42)" — matching the score that
  `CreatePracticeSessionTool` uses for difficulty selection. Past session accuracy trends for
  active topics are also injected.
- **Actual:** `mentor_context_builder.dart:222-227` injects raw weak-topic accuracy; no
  `ReadinessScorer` output or historical session accuracy trend is injected.

## Code analysis (file:line)

- `lib/features/mentor/services/mentor_context_builder.dart:222-227` — weak topics block
  uses `_masteryService.getWeakTopics()`; no `ReadinessScorer` call.
- `lib/features/mentor/services/mentor_context_builder.dart:64-84` — `MentorContextBuilder`
  constructor takes `masteryGraphServiceProvider` but no `ReadinessScorer` dependency.
- `lib/features/practice/services/readiness_scorer.dart:33` — `ReadinessScorer` class with
  `scoreQuestions()` (line 116) and `_computeScore()` (line 212) that produces a richer
  readiness score.
- `lib/features/mentor/services/tools/create_practice_session_tool.dart` — calls
  `scorer.scoreQuestions()` internally but the mentor context has no access to these scores.
- `lib/core/data/repositories/session_repository.dart` — `getByDate()` returns today's sessions
  only; no historical accuracy trend query consumed by the context builder.

## Solidification criteria

`MentorContextBuilder` accepts a `ReadinessScorer` dependency and calls it in
`buildContextPrompt()` to inject per-topic readiness scores (matching what
`CreatePracticeSessionTool` uses). A service test verifies the context prompt contains
readiness score lines when the scorer returns non-empty results. Past-session accuracy trends
for active topics are also injected.
