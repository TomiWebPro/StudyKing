# Tutor lesson questions not recorded in adherence score

Status: claimed by sk-solidifier at 2026-10-18T02:43:35Z
## Vision ref

`docs/vision_next_term.md` §3.2 (Planner roadmaps and adherence):
> "The planner must track actual daily progress (questions answered, minutes
> studied) against daily targets and surface an adherence score so students
> know whether they are on track."

`docs/vision_next_term.md` §3.1 (Multi-syllabus tracking):
> "Adherence is per-day and per-syllabus; question counts from all study
> activities — tutoring, practice, review — must feed the daily totals."

## Closeness: DRIFTING

The planner/adherence subsystem is implemented end-to-end
(`PlanAdherenceOrchestrator.recordActivity → PersonalLearningPlanService.recordDailyAdherence → calculateAdherenceScore`).
The practice session path correctly passes `actualQuestions` (see
`practice_session_screen.dart:595`). However, the **tutor lesson path** does not.

## Severity

Medium — Tutor sessions can involve many questions (student asks; tutor
answers; exercises completed), yet `_recordLessonActivity` only forwards
`actualMinutes` to `recordActivity`, leaving `actualQuestions` at its default
of `0`. The adherence score therefore ignores all question participation from
tutoring, which is a primary study activity. A student who does 20 questions
in a tutor session but 0 in practice will see a lower adherence score than
warranted, distorting the live-vs-prep progress picture.

## Affected area

- `lib/features/teaching/services/tutor_service.dart:386-394` —
  `_recordLessonActivity` calls `_planOrchestrator.recordActivity` with only
  `studentId` and `actualMinutes`; `actualQuestions` is omitted and defaults
  to `0`.
- `lib/features/teaching/services/tutor_service.dart:330` —
  `endLesson` calls `_recordLessonActivity(session)` during finalization;
  `session.questionsAsked` is available but not forwarded.
- `lib/core/services/plan_adherence_orchestrator.dart:268-271` —
  `recordActivity` accepts `int actualQuestions = 0` as an optional parameter.
- `lib/features/planner/services/personal_learning_plan_service.dart:624-663` —
  `recordDailyAdherence` requires `actualQuestions` and uses it in
  `calculateAdherenceScore(plannedQuestions, actualQuestions, ...)`.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:593-597`
  — contrast: practice path correctly passes `actualQuestions: _questions.length`.
- `lib/features/teaching/services/tutor_service.dart:411` —
  `session.questionsAsked` is already captured for the `Session` model save.

## Student impact

A student completes a 30-minute tutor lesson in which they answer 15 questions.
The daily adherence record stores `actualMinutes: 30, actualQuestions: 0`.
The planner's adherence score compares 0 actual questions against the day's
`targetQuestions`, producing an artificially low score. The student believes
they are behind on question targets even though they completed a substantive
tutoring session.

## Steps to reproduce (real student journey)

1. Student starts a tutor lesson and answers questions throughout (the
   `TutorSession` records `questionsAsked`).
2. Student ends the lesson — `endLesson` runs (see `tutor_service.dart:316`).
3. `endLesson` calls `_recordLessonActivity(session)` (line 330).
4. `_recordLessonActivity` calls `_planOrchestrator.recordActivity`
   (line 388) passing only `studentId` and `actualMinutes`;
   `actualQuestions` is not passed → defaults to `0`.
5. `recordActivity` → `recordDailyAdherence` computes adherence with
   `actualQuestions: 0` despite N questions having been answered.
6. Daily plan adherence score reflects 0 questions from the tutor session.

## Expected per vision vs Actual

- **Expected:** `_recordLessonActivity` forwards `actualQuestions:
  session.questionsAsked` to `recordActivity`, matching the practice path's
  behavior. The adherence score reflects the question count from the tutor
  session.
- **Actual:** `actualQuestions` is omitted and defaults to `0`; tutor-session
  question participation is invisible to adherence scoring.

## Solidification criteria

1. `tutor_service.dart:_recordLessonActivity` passes
   `actualQuestions: session.questionsAsked` to `_planOrchestrator.recordActivity`.
2. `test/features/teaching/services/tutor_service_test.dart` — test asserting
   that `_recordLessonActivity` (or `endLesson`) invokes `recordActivity` with
   `actualQuestions` equal to `session.questionsAsked` (stub the plan
   orchestrator with a fake and capture the argument).
3. No regression: practice path (`practice_session_screen.dart:595`) remains
   unchanged and still passes `actualQuestions`.
