# Scenario: Student practices, reviews answers, system adapts difficulty

**Persona:** Active learner using adaptive practice

## Goal

> "I just finished a practice session on Algebra. The system kept giving me
> harder questions after each correct answer, then easier ones when I got
> stuck. After reviewing my mistakes, it showed me exactly which topics
> need work and scheduled a follow-up lesson."

## Step expectations

| Step | Expectation | Current code | Status |
|------|------------|-------------|--------|
| 1. Student starts a practice session on a topic | The mentor should create a practice session targeting the student's current mastery level, pulling questions from the question bank. | `lib/features/mentor/services/tools/create_practice_session_tool.dart` — `CreatePracticeSessionTool` exists and is registered (`llmAgentToolsProvider:87-94`). Uses `ReadinessScorer` to pick question difficulty. | PASS |
| 2. Student answers a question incorrectly | The system should log the attempt, identify the weak sub-topic, and adapt — serving easier questions on the same concept or redirecting to a prerequisite. | `MasteryRecorder.recordAttempt` logs the attempt and updates the topic; `PracticeSessionScreen._reorderRemainingByDifficulty` moves easier questions forward and `_maybeQueueRetryVariant` adds a variant of the same question. `MasteryGraphService.getWeakTopics` and `ReadinessScorer` feed the mentor. | PASS |
| 3. Student reviews mistakes after the session | The system should show a breakdown of wrong answers, the underlying concept, and link to a remediation lesson or question variants. | `lib/features/practice/presentation/widgets/mistake_review_widget.dart` — `MistakeReviewWidget` shows each wrong answer with the markscheme explanation, a **concept tag** (`MistakeEntry.conceptLabel`), **variant availability count**, and per-card remediation buttons: "Try Variant" (`_startVariantRedo` in `practice_session_screen.dart`) and "Schedule Lesson" (routes to `/mentor`). | PASS |
| 4. System schedules a follow-up lesson on weak areas | After detecting weak topics via `get_weak_topics`, the mentor should propose scheduling a lesson on the struggling concept with confirmation. | `lib/features/mentor/services/tools/get_weak_topics_tool.dart` — registered (`llm_agent_providers.dart`). `ScheduleLessonTool` registered at `llm_agent_providers.dart`. Mentor uses `_pendingSchedule` for confirmation (`mentor_service.dart`). | PASS |
| 5. Student sees updated mastery progress | The mastery graph should reflect the practice and show improvement over time. | `MasteryRecorder.recordAttempt` updates the mastery after every answer and the dashboard shows it (`mastery_progress_card.dart`). The review after a session shows no mastery, and no screen shows how the mastery of a topic changed over time. | PARTIAL |

## Tool/context audit

### Tools needed vs. tools available

| Tool needed | Available? | File |
|---|---|---|
| `create_practice_session` (start a practice session at current mastery) | YES | `lib/features/mentor/services/tools/create_practice_session_tool.dart` |
| `get_weak_topics` (identify struggling concepts) | YES | `lib/features/mentor/services/tools/get_weak_topics_tool.dart` |
| `get_lesson_history` (review past lessons and mistakes) | YES | `lib/features/mentor/services/tools/get_lesson_history_tool.dart` |
| `schedule_lesson` (book follow-up on weak areas) | YES | `lib/features/mentor/services/tools/schedule_lesson_tool.dart` |
| `get_student_stats` (show mastery progress) | YES | `lib/features/mentor/services/tools/get_student_stats_tool.dart` |
| `review_mistakes` (detailed review of wrong answers) | YES | `lib/features/mentor/services/tools/review_mistakes_tool.dart` — `ReviewMistakesTool` registered at `lib/core/providers/llm_agent_providers.dart`. Returns wrong answers with markscheme explanations and linked concepts, reachable through AgentLoop in `tool_trace_coverage_test.dart`. |

**Gap:** All 6 needed tools now exist (`review_mistakes` is registered at `llm_agent_providers.dart` and traced in `tool_trace_coverage_test.dart`). No missing-tools issue for this scenario.

### Context the LLM needs vs. what AgentLoop injects

| Context needed | Injected? | File |
|---|---|---|
| Current mastery state (weak topics, accuracy) | YES | `mentor_context_builder.dart` — `_loadWeakTopics` → `getWeakTopics` |
| Readiness scores per topic | YES | `readiness_scorer.dart` — `ReadinessScorer.topicReadiness` injected into mentor context via `MentorContextBuilder._loadTopicReadiness()` (lines 300-321 in `mentor_context_builder.dart`) |
| Past session results (mistakes, time spent) | YES | `mentor_context_builder.dart` — `_buildMistakeLines()` injects per-question accuracy snapshot; `mentor_context_builder.dart` injects today's study time + per-subject breakdown |
| Lesson history (remediation links) | YES | `mentor_context_builder.dart` — `loadUpcomingLessons`; `get_lesson_history_tool.dart` available |

**Gap:** None for context injection or the review surface. Step 3 (review-mistakes UI) is now PASS — `MistakeReviewWidget` renders concept tag + variant availability + remediation actions, wired from `practice_session_screen.dart`. Step 5 (mastery progress in the review UI) remains PARTIAL — mastery stats are shown via `get_student_stats` but not inside the review sheet itself.

## Comprehension rubric

| Criterion | Assessment |
|---|---|
| Reading level | PASS — `l10n` strings keep feedback at ~6th-grade level. |
| Actionability (one clear next action) | PASS — the review sheet surfaces per-card remediation (Try Variant when variants exist, Schedule Lesson) plus the bottom-row Redo, giving exactly one clear next step per mistake. |
| Confirmation discipline (no silent schedule changes) | PASS — `MentorService._pendingSchedule` enforces explicit confirmation (`mentor_service.dart`). |

## Validation Results

Traced against code at:
`lib/features/practice/services/readiness_scorer.dart`,
`lib/core/services/mastery_graph_service.dart` (full file),
`lib/features/mentor/services/tools/create_practice_session_tool.dart`,
`lib/features/mentor/services/tools/get_weak_topics_tool.dart`,
`lib/core/data/models/mastery_state_model.dart`.

- Step 1: PASS — `CreatePracticeSessionTool` is registered and callable from the agent.
- Step 2: PASS — readiness scoring feeds back into the LLM context via `MentorContextBuilder` (readiness scores + recent accuracy trend injected at `mentor_context_builder.dart`).
- Step 3: PASS — `MistakeReviewWidget` (`mistake_review_widget.dart`) shows each wrong answer with markscheme explanation, concept tag, variant availability, and Try Variant / Schedule Lesson remediation actions, wired from `practice_session_screen.dart:_showMistakeReview`.
- Step 4: PASS — `get_weak_topics` + `schedule_lesson` are reachable through AgentLoop.
- Step 5: PARTIAL — the dashboard shows the updated mastery, but neither the review nor any chart shows the change over time.

Tool audit: 6 of 6 needed tools exist; `review_mistakes` is FOUND.
RESULT: all needed tools available (0 missing).
Context audit: readiness scores, recent accuracy trend, and per-question mistake snapshot all injected into mentor context (`mentor_context_builder.dart`).
**Last re-traced:** 2026-12-31 against commit `f11219e01`
