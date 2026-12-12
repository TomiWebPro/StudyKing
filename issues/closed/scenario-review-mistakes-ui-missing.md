# Scenario: review-mistakes UI absent despite agent tool existing

Status: claimed by vision-solidifier at 2026-10-25T02:18:15Z (took over from sk-solidifier, stale)
- **Vision ref:** `agent_must_read.md` line 98: "The question system is central to the product vision: …questions should be organized, categorized, linked to sources/topics/syllabi, expanded through generated variants, and used to measure understanding, identify weak areas, and drive adaptive revision." §Teaching mode: "review student answers… provide immediate corrective feedback." `docs/vision_next_term.md` §2.1: scenario trace must prove every agent tool is reachable AND that the student can follow the remediation path end-to-end (not just via a tool call, but via a visible UI).

- **Closeness:** DRIFTING. The `review_mistakes` agent tool exists and is registered in `llmAgentToolsProvider` (reachable through `AgentLoop`, traced in `tool_trace_coverage_test.dart`). However, the **dedicated review-mistakes UI** — a screen or widget where a student can browse their wrong answers, see the markscheme explanation, view variant questions, and book a remedial lesson — does **not** exist. Students must replay the practice session UI or navigate manually. The gap is not in the mentor context (which now correctly injects per-question accuracy + variant availability — see `scenario-practice-readiness-not-injected`, closed) but in the **student-facing review surface**.

## Severity

`MAJOR` — the vision explicitly promises that students "review student answers" and "provide immediate corrective feedback." Without a dedicated mistakes-review UI, students cannot close the remediation loop (review → variants → lesson) in a guided, visible way.

## Affected area

`lib/features/practice/` — no `PracticeReviewScreen` or `MistakeReviewWidget` exists.
`lib/features/mentor/services/tools/review_mistakes_tool.dart` — the tool works but has no UI counterpart.
`dry-run-test/scenario_practice_review_adaptive.md:67` — Step 3 PARTIAL ("no dedicated review-mistakes tool or view").
`dry-run-test/scenario_practice_mistake_review.md:65` — Step 2 PARTIAL ("no dedicated review-mistakes UI").

## Description

A student completes a practice session and 3 questions tripped them up. The vision says the app should show each wrong answer with the explanation, flag the underlying concept, and offer 2 variant questions to try again. Today, the `ReviewMistakesTool` exists (agent-facing) and returns wrong answers with markscheme explanations and linked concepts, but there is no **student-facing UI screen** to review mistakes. The practice session replay is the only path, which does not surface the markscheme explanation, concept link, or variant generation in a focused review flow.

## Student impact

A student finishes practice and wants to understand their mistakes. They cannot open a "Review Mistakes" screen that shows each wrong answer, the correct markscheme, the concept it tested, and buttons to try a variant or schedule a lesson. They must replay the session and manually piece together what went wrong — increasing friction, reducing retention, and breaking the remediation loop the vision promises.

## Steps to reproduce (student journey)

1. Student completes a practice session with 3 incorrect answers.
2. Student expects a "Review My Mistakes" button that opens a structured review: each wrong answer → markscheme explanation → concept tag → "Try Variant" / "Schedule Lesson."
3. No such UI exists. The only path is replaying the practice session.

## Expected per vision vs Actual in code

- **Expected:** a dedicated `MistakeReviewScreen` / widget reachable from the practice results, showing each wrong answer with its markscheme explanation, concept tag, variant availability, and remediation actions.
- **Actual:** `review_mistakes_tool.dart` exists (agent tool) but no `lib/features/practice/presentation/` screen for mistake review; `MistakeRepository` / `practice_sessions_repository.dart` store the data but no review UI consumes it.

## Code analysis

- `lib/features/mentor/services/tools/review_mistakes_tool.dart` — agent tool exists, returns structured mistake data.
- `lib/core/data/repositories/practice_session_repository.dart` — persists session + answers but no dedicated review UI.
- `lib/features/practice/data/models/question_attempt_model.dart` — `QuestionAttempt` model exists with `isCorrect`, `selectedAnswer`, `timeSpentMs`.
- `lib/features/practice/` — no `*review*` screen or widget under `presentation/`.

## Solidification criteria (student-facing "done")

1. Add a `PracticeMistakeReviewScreen` (or widget) that consumes `QuestionAttempt` + `Markscheme` data for wrong answers, showing: the question, the markscheme explanation, the concept tag, variant availability count, and buttons to "Try Variant" (calls `enqueue_question_variants`) or "Schedule Lesson" (calls `ScheduleLessonTool`).
2. Wire the screen to the practice session results (post-session summary or a "Review Mistakes" button).
3. A widget test using `ProviderScope` overrides + fakes (no Hive I/O) asserting the review screen renders question text, markscheme text, concept tag, and variant count for a given set of wrong `QuestionAttempt`s.
4. Update `dry-run-test/scenario_practice_review_adaptive.md` Step 3 → PASS and `dry-run-test/scenario_practice_mistake_review.md` Step 2 → PASS after the UI ships.
