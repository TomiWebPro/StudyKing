# Tutor-persisted question gets difficulty derived from the student's answer score (wrong field)
Status: claimed by opencode-agent at 2026-10-11T20:48:27Z

**Severity:** minor
**Affected area:** Teaching — `lib/features/teaching/services/tutor_service.dart` (`_persistExercisesAsQuestions`)
**Reported by:** codebase audit

## Description

When a tutor session's captured exercise is persisted as a `Question`, its `difficulty` is computed from the **student's evaluation score**:

```dart
final question = Question(
  ...
  difficulty: (evalResult.score * 5).round().clamp(1, 5),
  ...
);
```

`evalResult.score` (0.0–1.0) is how well the student answered, not the question's inherent difficulty. A student who answers perfectly gets the exercise saved as a difficulty-5 (hardest) question; a struggling student's question is saved as difficulty-1. The persisted question bank's difficulty metadata is therefore random with respect to the question itself, which corrupts downstream difficulty bucketing (exam `selectQuestions` easy/medium/hard buckets, difficulty-filtered practice).

## Steps to reproduce

1. In a tutor session, answer a captured exercise perfectly (eval score ≈ 1.0) and end the session so the exercise is persisted.
2. Open the question bank and inspect the saved question's difficulty.
3. Repeat with a poor answer (eval score ≈ 0.2).

**Expected vs Actual**

- **Expected:** the persisted question's difficulty reflects the question itself (e.g. the exercise's configured/default difficulty, or an LLM-estimated difficulty of the question text) — independent of who answered it.
- **Actual:** difficulty = `(studentScore * 5).round().clamp(1, 5)` — the same question is saved as hard or easy depending on the student's performance.

## Code analysis

- `lib/features/teaching/services/tutor_service.dart:571-591` — `Question(...)` construction; line 575 sets `difficulty: (evalResult.score * 5).round().clamp(1, 5)` from `manager.lastEvaluationResult` (line 560).
- `lib/features/practice/services/exam_session_service.dart:194-196` — exam selection buckets questions by `difficulty <= 1` / `== 2` / `>= 3`, so mis-stored difficulty skews exam composition.

## Suggested approach

Stop deriving difficulty from `evalResult.score`. Use a question-intrinsic difficulty: the exercise's own difficulty when available, an LLM-estimated difficulty from the question text, or a sane default (e.g. 3) until estimated. Add a unit test asserting the persisted question's difficulty is invariant across different `evalResult.score` values for the same exercise.
