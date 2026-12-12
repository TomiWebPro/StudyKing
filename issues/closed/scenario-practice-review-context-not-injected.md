# Mentor context does not inject per-question accuracy or variant availability for practice review

Status: claimed by tomi@Automation:pid3966409 at 2026-10-17T18:42:16Z
## Vision ref

`agent_must_read.md` §83 (adaptive practice and mastery):
> "the system should continuously test understanding, focus on weak areas, revisit old
> content intelligently, and optimize for retention and mastery."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects (gap →
> context-enrichment issue)."

Dry-run-test `scenario_practice_mistake_review.md` (Tool/context audit):
> "Session accuracy by question/concept — NO. `study_progress_tracker.dart` tracks sessions
> but mentor context does not inject per-question accuracy."
> "Variant availability (already generated variants for this concept) — NO.
> `question_variant_service.dart` generates variants but mentor context does not know
> which variants exist for a concept."

## Closeness: MISSING

`MentorContextBuilder.buildContextPrompt()` injects **weak topics** (aggregated per-topic
accuracy from `_masteryService.getWeakTopics()`, lines 222-227) and **session activity today**
(count of sessions, late-night count, lines 268-278). But it does **not inject per-question
accuracy** from recent practice sessions, nor does it tell the LLM which **question variants**
have already been generated for a concept. When a student says "I got question 3 wrong on the
aldol condensation quiz," the mentor context has no question-level accuracy data to reference
and cannot offer variant questions because it doesn't know which variants exist.

## Severity

Medium — the mentor cannot conduct targeted mistake review conversationally. After a practice
session, the mentor cannot cite "you missed question 3 on concept X" or offer "here's a variant
on the same concept" because per-question accuracy and variant availability are absent from the
context. The student is redirected to UI navigation instead of staying in the dialogue.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart` — `buildContextPrompt()` (lines 86-306)
  injects weak topics (aggregate) and session counts, but no per-question accuracy.
- `lib/core/data/repositories/session_repository.dart` — may have per-question attempt records
  but the context builder does not query them.
- `lib/features/questions/services/question_variant_service.dart` — generates variants but no
  method is consumed by the context builder to report variant availability.

## Description

- `MentorContextBuilder.buildContextPrompt()` lines 222-227: injects weak topics via
  `_loadWeakTopics()` → `_masteryService.getWeakTopics()`, which returns topics below a mastery
  threshold with aggregate accuracy. This is **topic-level**, not **question-level**.
- Lines 268-278: injects session count and late-night session count — not per-question results.
- No method queries `SessionRepository` for "questions answered incorrectly in the most recent
  session" or `QuestionMasteryState` per question to inject into the context.
- No method queries `QuestionVariantService` or `QuestionRepository` for "variants already
  generated for weak topic X" — the LLM has no awareness of what remediation content is
  available without calling a tool.
- `CreatePracticeSessionTool` (`create_practice_session_tool.dart:6`) consumes the scorer but
  the mentor **context** (system prompt) does not include the scorer's output.

## Student impact

A student finishes a practice session and tells the mentor: "I got 3 questions wrong — walk
me through my mistakes." The mentor's context has weak-topic accuracy (e.g. "Aldol condensation:
40%") but not the specific questions missed, their markscheme explanations, or which variants
are available for remediation. The mentor must call `review_mistakes` (a tool) and
`create_practice_session` (another tool) — but it doesn't even know from context which
questions were wrong or what variants exist, so it cannot intelligently scope the review.

## Steps to reproduce

1. Student completes a practice session with 3 incorrect answers.
2. In mentor chat, ask: "Show me my mistakes and explain what concept each tested."
3. Observe: `MentorContextBuilder.buildContextPrompt()` injects weak topics (lines 222-227) but
   no per-question accuracy. The mentor cannot reference specific wrong questions from the
   session without calling `review_mistakes` (which itself has no context of what was wrong).

## Expected per vision vs Actual

- **Expected:** The context builder queries the most recent session's per-question results and
  injects "Recent incorrect: Q3 (aldol condensation, 40% accuracy), Q7 (stereochemistry, 30%)"
  and "Available variants for aldol condensation: 2 generated."
- **Actual:** `mentor_context_builder.dart:222-227` injects only aggregate weak-topic accuracy.
  No per-question accuracy or variant availability is injected into the system prompt.

## Code analysis (file:line)

- `lib/features/mentor/services/mentor_context_builder.dart:222-227` — weak topics block
  injects `topic.topicId` + `formatPercent(topic.accuracy * 100)` (topic-level, not
  question-level).
- `lib/features/mentor/services/mentor_context_builder.dart:268-278` — session count and
  late-night count; no per-question attempt breakdown.
- `lib/core/data/models/session_model.dart` — `Session` model stores start/end times; per-question
  results are in `QuestionMasteryState` (`mastery_state_model.dart:1`) but never queried by
  the context builder.
- `lib/features/questions/services/question_variant_service.dart` — `generateVariants` /
  `getVariantsForQuestion` exist but no method is called by `MentorContextBuilder`.

## Solidification criteria

`MentorContextBuilder.buildContextPrompt()` injects a bounded per-question accuracy snapshot
("3 wrong answers from last session: Q3 on X (40%), Q7 on Y (30%)") and a variant-availability
summary ("2 variants already generated for X") when a practice session was recently completed.
A service test verifies the context prompt contains per-question accuracy lines when the session
repository returns incorrect answers.
