# Scenario: Student reviews practice mistakes and receives targeted remediation

**Persona:** Student doing review-after-practice

## Goal

> "I finished a practice session and 3 questions tripped me up. The app showed
> me each one with the explanation, flagged the underlying concept I missed,
> and offered 2 variant questions to try again. If I still struggle, it books
> a follow-up lesson on that concept."

## Step expectations

| Step | Expectation | Current code | Status |
|------|------------|-------------|--------|
| 1. Student completes a practice session | After the last question, the system shows a summary: correct answers, wrong answers, time spent, and weak topics. | `lib/core/services/study_progress_tracker.dart` — tracks attempts/sessions. `lib/core/data/models/mastery_state_model.dart` — `MasteryState` tracks accuracy per topic. `lib/features/mentor/services/tools/get_student_stats_tool.dart` — surfaces stats. | PASS |
| 2. System shows wrong answers with explanations | Each incorrect question should display with the markscheme explanation and a link to the concept it tested. | `lib/features/practice/presentation/widgets/mistake_review_widget.dart` — `MistakeReviewWidget` shows each wrong answer with the markscheme explanation plus a **concept tag** (`MistakeEntry.conceptLabel`), surfaced automatically after every practice/exam session. | PASS |
| 3. System offers variant questions on the same concept | For each wrong answer, the system should generate or fetch variant questions from the same difficulty/difficulty-adjusted to reinforce. | `PracticeSessionScreen._maybeQueueRetryVariant` puts an existing variant right after the wrong answer and "Try Variant" (`_startVariantRedo`) re-tests with one. Variants come from `enqueue_question_variants` or the question bank; a wrong answer does not generate any, so a question without variants is repeated unchanged. | PARTIAL |
| 4. Student still struggles after variants | The mentor should propose scheduling a lesson or practice session on the prerequisite concept, with confirmation. | `lib/features/mentor/services/tools/get_weak_topics_tool.dart` — identifies weak areas. `ScheduleLessonTool` and `CreatePracticeSessionTool` are registered. `MentorService._pendingSchedule` enforces confirmation. | PASS |
| 5. Mistake review updates mastery | After the review, the mastery state for the concept should reflect the remediation attempt (improved or still-at-risk). | `lib/features/practice/data/repositories/mastery_graph_repository.dart` — persists mastery updates. `lib/core/services/mastery_graph_service.dart` — `updateMasteryState`. `RefreshMasteryTool` registered (`llm_agent_providers.dart`). | PASS |

## Tool/context audit

### Tools needed vs. tools available

| Tool needed | Available? | File |
|---|---|---|
| `get_student_stats` (session summary) | YES | `lib/features/mentor/services/tools/get_student_stats_tool.dart` |
| `get_weak_topics` (identify struggling concepts) | YES | `lib/features/mentor/services/tools/get_weak_topics_tool.dart` |
| `enqueue_question_variants` (generate follow-up variants) | YES | `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart` |
| `create_practice_session` (remediation practice) | YES | `lib/features/mentor/services/tools/create_practice_session_tool.dart` |
| `schedule_lesson` (book remedial lesson) | YES | `lib/features/mentor/services/tools/schedule_lesson_tool.dart` |
| `review_mistakes` (detailed mistake review UI) | YES | `lib/features/mentor/services/tools/review_mistakes_tool.dart` — returns wrong answers with markscheme explanations and linked concepts, reachable through AgentLoop. |

**Gap:** None for conversational review — the `review_mistakes` agent tool is now registered in `llmAgentToolsProvider`. (Per-question accuracy and variant availability are now injected into mentor context — see Context audit below.)

### Context the LLM needs vs. what AgentLoop injects

| Context needed | Injected? | File |
|---|---|---|
| Session accuracy by question/concept | YES | `mentor_context_builder.dart` — `_buildMistakeLines()` injects per-question accuracy snapshot with concept labels resolved from `QuestionRepository` |
| Variant availability (already generated variants for this concept) | YES | `mentor_context_builder.dart` — variant count injected per-question in the mistakes block |
| Remediation history (prior review attempts) | YES | `get_lesson_history_tool.dart` shows past lessons. `conversation_repository.dart` persists conversation data. |

**Gap:** None for context injection. Step 2 (review-mistakes UI) is now PASS — `MistakeReviewWidget` renders each wrong answer with markscheme explanation, concept tag, variant availability, and Try Variant / Schedule Lesson remediation actions (wired from `practice_session_screen.dart`). Step 3 remains PARTIAL — variants are enqueued as off-period prep tasks, not immediately served; the review sheet re-tests only already-generated variants.

## Comprehension rubric

| Criterion | Assessment |
|---|---|
| Reading level | PASS — markscheme explanations use `l10n` strings. |
| Actionability (one clear next action) | PASS — the review sheet surfaces one clear next step per mistake (Try Variant when variants exist, Schedule Lesson, or bottom-row Redo). |
| Confirmation discipline | PASS — scheduling requires explicit confirmation (`mentor_service.dart`). |

## Validation Results

Traced against code at:
`lib/core/services/study_progress_tracker.dart`,
`lib/features/questions/services/question_variant_service.dart`,
`lib/features/mentor/services/tools/get_weak_topics_tool.dart`,
`lib/features/practice/data/repositories/mastery_graph_repository.dart`,
`lib/core/data/models/markscheme_model.dart`.

- Step 1: PASS — session summary stats are available via `get_student_stats`.
- Step 2: PASS — `MistakeReviewWidget` (`mistake_review_widget.dart`) shows each wrong answer with the markscheme explanation, a concept tag, variant availability, and Try Variant / Schedule Lesson remediation actions after every practice session.
- Step 3: PARTIAL — existing variants are served at once, but a wrong answer on a question without variants does not create one.
- Step 4: PASS — `get_weak_topics` + `create_practice_session` + `schedule_lesson` all reachable.
- Step 5: PASS — `RefreshMasteryTool` + MasteryGraphService update mastery state.

Tool audit: 6 of 6 needed tools exist; `review_mistakes` is FOUND.
RESULT: all needed tools available (0 missing).
Context audit: per-question accuracy + variant availability now injected into mentor context (`mentor_context_builder.dart`).
**Last re-traced:** 2026-12-31 against commit `f11219e01`
