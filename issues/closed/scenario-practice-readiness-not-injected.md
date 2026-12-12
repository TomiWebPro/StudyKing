# Mentor context does not inject readiness scores or past session accuracy

Status: claimed by vision-solidifier at 2026-10-21T00:35:55Z
## Vision ref

`docs/vision_next_term.md` §3.1: "List context the LLM *needed* (mastery weak topics?
adherence? lesson history? uploaded PDFs?) vs what `AgentLoop` system prompt actually
injects (gap → context-enrichment issue)."

`docs/vision_next_term.md` §2.1: "Agentic behaviour tests that justify the ailab grant
model."

## Closeness assessment

DRIFTING — `ReadinessScorer` (`readiness_scorer.dart:16`) exists and is used by
`CreatePracticeSessionTool` to pick question difficulty, and
`MasteryGraphService.getWeakTopics` is injected into the mentor context
(`mentor_context_builder.dart:195-200`). However, the **readiness score per topic** and
**past session accuracy by question/concept** are NOT injected into the mentor context
prompt. This means the mentor LLM can say "review Fractions" but cannot explain *why*
the student is struggling (e.g. "your accuracy on equivalent-fractions word problems
is 30%") or tailor remediation to the specific sub-skill.

## Severity

Medium — the mentor can identify weak topics but cannot personalise remediation because
it lacks the granular readiness + session-accuracy context.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart:195-208` — injects weak
  topics and today's study time, but NOT readiness scores or past session accuracy.
- `lib/features/practice/services/readiness_scorer.dart:16` — computes readiness but
  is only consumed by `CreatePracticeSessionTool`, not by context builder.
- `lib/core/services/study_progress_tracker.dart` — tracks session accuracy but does not
  surface it to mentor context.
- `dry-run-test/scenario_practice_review_adaptive.md:42-43` — "Readiness scores per
  topic | PARTIAL | ...", "Past session results (mistakes, time spent) | NO".

## Description

A student says "I keep getting fractions questions wrong." The mentor can call
`get_weak_topics` and see that Fractions is weak, but cannot see the readiness score
(e.g. 0.3 on a 0–1 scale) or the historical session accuracy (e.g. "last 3 sessions,
60% on word problems, 90% on arithmetic"). Without this context, the mentor gives
generic advice ("practice fractions") rather than targeted remediation
("let's review equivalent fractions — your accuracy there is 30%").

## Steps to reproduce

1. Student has completed 3 practice sessions on fractions with varying accuracy.
2. Student asks the mentor: "Why do I keep struggling with fractions?"
3. Mentor calls `get_weak_topics` → returns ["Fractions"] but no readiness score or
   session breakdown.
4. Mentor cannot cite specific sub-topic accuracy or readiness trends.

## Expected per vision vs Actual

- **Expected:** Mentor context prompt includes readiness scores per weak topic and a
  summary of past session accuracy (e.g. "Fractions readiness: 0.3; last 3 sessions:
  60%, 45%, 70% on word-problem sub-type").
- **Actual:** Mentor only sees the weak-topics list; readiness and session accuracy are
  not in the system prompt.

## Solidification criteria

Extend `MentorContextBuilder` to inject `ReadinessScorer` results and a compact past-
session-accuracy summary into the mentor context prompt. Add a test verifying the
context string contains readiness or session-accuracy data. Update
`dry-run-test/scenario_practice_review_adaptive.md` and
`dry-run-test/scenario_practice_mistake_review.md` context-audit tables.
