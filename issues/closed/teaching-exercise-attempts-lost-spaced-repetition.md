# Teaching exercises vanish into one synthetic attempt — in-class mistakes never reach mastery, spaced repetition, or practice

Status: claimed by vision-solidifier at 2026-11-22T02:10:12Z (took over from vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §14 ("questions ... used to measure understanding, identify weak areas"), §41-42 ("review student answers", "provide immediate corrective feedback"), §86-96 ("adaptive practice ... focus on weak areas, revisit old content intelligently", "performance history", "weak/strong topic areas"). Next-term §3.1 (agent needs mastery/attempt context) and §4.1 (mastery/plan refresh from real interactions).

## Closeness: FRAGILE

Live teaching delivery, evaluation, recap, and context injection are close to the vision. The **write-back of in-lesson exercise performance is not**: a lesson where the student answers six exercises and gets three wrong produces at most one persisted question (the last one), zero `StudentAttempt` rows, zero SM-2 review scheduling, and a single synthetic mastery record keyed to `tutor_<sessionId>` — a question id that does not exist in the question bank. So the most direct "structured interaction with questions" the product has is functionally invisible to the adaptive layer it is supposed to drive.

## Severity

Major — the adaptive-practice loop cannot learn from what happens in class.

## Affected area

- Teaching (exercise evaluation → lesson end persistence)
- Mastery / spaced repetition / practice (read side)

## Description

During a lesson, every student exercise answer is evaluated by `ExerciseEvaluator` and stored only in memory (`ConversationManager.lastEvaluationResult`, `exerciseCount`, `correctCount`). At `endLesson`:

1. `_persistExercisesAsQuestions` (`tutor_service.dart:1045-1089`) reads only `manager.lastEvaluationResult` and `manager.capturedExerciseQuestion` (the last captured exercise) and creates **one** `Question`. Exercises 1..n-1 are discarded — they are never added to the bank, so variants, search, and review can never use them.
2. No `StudentAttempt` is created for any in-class exercise; `AttemptRepository` is never touched by teaching (`lib/features/teaching/` has no attempt references).
3. No SM-2 scheduling runs for the persisted exercise (`Question.nextReview` / `srDataJson` untouched).
4. Per-question mastery is not recorded. Instead `_recordMasteryAttempt` (`tutor_service.dart:517-528`) collapses the whole session into one attempt with `questionId: 'tutor_${session.id}'` and `isCorrect: session.accuracy > 0.5`. `MasteryGraphService.recordAttempt` then writes a `QuestionMasteryState` for that phantom id (`mastery_graph_service.dart:70-93`).
5. Consequence on the read side: `getAtRiskQuestions` (`mastery_graph_service.dart:156-162`) can return phantom `tutor_*` ids; `_startAtRiskPractice` (`practice_screen.dart:~515`) filters `allQuestions` by those ids and silently drops them, and `MistakeReviewService`/reviews never see in-class mistakes because there are no attempts.

This contradicts the vision's core promise that "student progress should be measurable directly from structured interactions with questions" — the richest interaction (live tutoring) measures nothing at question granularity.

## Student impact

A student who gets 3 of 6 exercises wrong in a lesson gets no review queue for those mistakes, no weak-topic evidence beyond one coarse topic nudge, and cannot re-practice the exact questions they failed. The next lesson's mastery context understates the struggle; spaced repetition only ever sees practice-screen work.

## Steps to reproduce

1. Student starts a 30-minute Chemistry lesson on "Stoichiometry".
2. Tutor asks six exercises; student answers four correctly and two incorrectly.
3. Student ends the lesson.
4. Open Practice → spaced repetition / at-risk: none of the two missed exercises are scheduled; the question bank contains at most the last exercise and it has no attempt record.
5. Open Mentor/weak areas: topic mastery moved by one aggregate record, not by the six real answers.

## Expected per vision vs Actual in code

- **Expected:** each evaluated lesson exercise persists as a `Question` and records a `StudentAttempt` that updates SM-2 next review, per-question mastery, and topic mastery, exactly like a practice-screen answer.
- **Actual:** only the last exercise is persisted; no attempts; SM-2 untouched; one synthetic `tutor_<sessionId>` mastery record per lesson.

## Code analysis (file:line)

- `lib/features/teaching/services/conversation_manager.dart:663-706` — evaluation keeps only aggregate counters and `lastEvaluationResult`; no per-exercise history.
- `lib/features/teaching/services/conversation_manager.dart:136-137,199` — single `lastEvaluationResult` / `capturedExerciseQuestion` fields.
- `lib/features/teaching/services/tutor_service.dart:484-496` — `endLesson` pipeline calls `_recordMasteryAttempt` then `_persistExercisesAsQuestions`.
- `lib/features/teaching/services/tutor_service.dart:517-528` — aggregate synthetic attempt (`questionId: 'tutor_${session.id}'`, `isCorrect: accuracy > 0.5`).
- `lib/features/teaching/services/tutor_service.dart:1045-1089` — persists one question from `lastEvaluationResult`, no attempt/SR.
- `lib/features/practice/services/mastery_recorder.dart:163-272` — the correct single source of truth for attempt + SM-2 + mastery that teaching bypasses.
- `lib/features/practice/providers/practice_providers.dart:88-97` — `masteryRecorderProvider` already exists and is not wired into teaching.

## Solidification criteria

- Answering N exercises in a lesson yields N persisted questions and N `StudentAttempt` records (verified by a service test with a hand-written fake recorder).
- Each attempt updates per-question mastery and SM-2 next review via `MasteryRecorder.recordAttempt`; no `tutor_<sessionId>` phantom id is written when real per-exercise attempts exist.
- The synthetic aggregate attempt remains only as a fallback when no per-exercise evaluation history is available.
- A missed in-class exercise becomes visible to at-risk/weak-area queries for the student.
