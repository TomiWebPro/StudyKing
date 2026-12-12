# Exercise question captured after evaluation — question bank gets teaching text
Status: claimed by opencode-agent-1791923778 at 2026-10-13T20:36:19Z
## Severity
High — silent, persistent question-bank corruption plus blind exercise evaluation

## Affected area
`lib/features/teaching/services/conversation_manager.dart` (`sendMessage`,
`_detectExerciseRequest`, `_evaluateExerciseResponse`); consumer
`lib/features/teaching/services/tutor_service.dart` (`_persistExercisesAsQuestions`)

## Description
In `sendMessage`, the exercise-detection call `_detectExerciseRequest(content)`
runs as the **last** statement (`:303`), i.e. *after* the LLM response has been
streamed and after the capture block (`:294-297`). The capture block therefore
always sees `_pendingExerciseQuestionCapture == false` in the turn where the
student requests an exercise, so the generated exercise question is never
captured.

Consequences, traced turn by turn:

1. **Turn N** (student: "give me an exercise", phase=teaching): the LLM streams
   the exercise question, but the capture block at `:294` runs while the flag is
   still false → question **not** captured. `_detectExerciseRequest` then sets
   `phase = exercise` and `_pendingExerciseQuestionCapture = true`.
2. **Turn N+1** (student answers): `phase == exercise` →
   `_evaluateExerciseResponse` (`:380`) calls `ExerciseEvaluator.evaluate(question:
   _lastExerciseQuestion)` with `_lastExerciseQuestion == ''` (initial value;
   `transitionToExercise()` is never called from production code). The evaluation
   LLM call runs with **no question context**. After streaming, the capture block
   now sees the flag true and stores turn N+1's *teaching* reply as
   `_lastExerciseQuestion`.
3. **endLesson** → `TutorService._persistExercisesAsQuestions`
   (`tutor_service.dart:607-609`) uses `manager.capturedExerciseQuestion`
   (the teaching reply) as `Question.text` and writes it into the question bank.

## Steps to reproduce
1. Start a lesson and ask the tutor for an exercise.
2. Answer the exercise.
3. End the lesson.

**Expected vs Actual**

- **Expected:** the exercise question generated in turn N is captured, used as
  the evaluation context in turn N+1, and persisted as the question text.
- **Actual:** the evaluation runs with an empty question, and the question bank
  receives the tutor's follow-up teaching text as the question.

## Code analysis
- `lib/features/teaching/services/conversation_manager.dart:303` —
  `_detectExerciseRequest(content)` is the last statement of `sendMessage`;
  `:294-297` capture runs before it.
- `lib/features/teaching/services/conversation_manager.dart:68` —
  `_lastExerciseQuestion` starts as `''`; only set at `:295`.
- `lib/features/teaching/services/conversation_manager.dart:380` — evaluator
  receives `_lastExerciseQuestion`.
- `lib/features/teaching/services/tutor_service.dart:607-609` — persisted
  `Question.text` comes from `capturedExerciseQuestion`.
- No test references `capturedExerciseQuestion` (grep of `test/`).

## Suggested approach
Move `_detectExerciseRequest(content)` from the end of `sendMessage` to before
the prompt build (`final entry = _prompts.tutorMessage(...)`), so the flag is
set in the same turn the question is generated: the request turn then builds the
exercise-phase prompt, streams the question, and the capture block stores it.
The answer turn evaluates against the captured question and no longer overwrites
it. Add unit tests in
`test/features/teaching/services/conversation_manager_test.dart` covering:
capture on request, evaluation receives the captured question, and the captured
question surviving the follow-up turn.
