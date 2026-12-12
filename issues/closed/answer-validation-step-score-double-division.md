# `_calculateStepScore` double-divides by step count — fully correct step answers score the per-step average, not full points
Status: claimed by opencode-agent at 2026-10-11T11:52:33Z

**Severity:** minor
**Affected area:** Core services — `lib/core/services/answer_validation_service.dart` (`_calculateStepScore`, used by `validateWithEvaluation`)
**Reported by:** codebase audit

## Description

```dart
double _calculateStepScore(List<EvaluationStep> steps, String userAnswer) {
  ...
  final totalPoints = steps.fold(0.0, (sum, step) => sum + step.points);
  if (totalPoints == 0) return matchedSteps / steps.length;
  return (matchedSteps / steps.length) * (totalPoints / steps.length);   // line 222
}
```

The proportional score should be `(matchedSteps / steps.length) * totalPoints`. The extra `/ steps.length` means a **fully correct answer scores `totalPoints / steps.length`** (the average points per step) instead of `totalPoints` — students lose points on every multi-step evaluation with non-uniform weights.

Example: steps `[points: 2.0, points: 5.0]`, answer contains both required answers → `(2/2) * (7/2) = 3.5` instead of `7.0`. The formula is only accidentally correct for single-step evaluations (`steps.length == 1`); with uniform 1.0 points and 2 steps a perfect answer scores 1.0 instead of 2.0.

The degenerate branch (`totalPoints == 0`) is fine (`matchedSteps / steps.length`).

Note: `validateWithEvaluation` currently has no production callers in `lib/` (only `test/core/services/answer_validation_service_test.dart`), so this is latent — but it is a definite math error in a public method, and the existing tests only assert `isCorrect`, never `score`, so the bug is invisible to the suite.

## Steps to reproduce

1. Build a `QuestionEvaluation` with `evaluationType: EvaluationType.stepBased` and steps `[EvaluationStep(stepNumber: '1', requiredAnswer: 'a', points: 2.0), EvaluationStep(stepNumber: '2', requiredAnswer: 'b', points: 5.0)]`.
2. Call `validateWithEvaluation(evaluation, 'a b')` (contains both answers).

**Expected vs Actual**

- **Expected:** `score == 7.0` (all steps matched, full points).
- **Actual:** `score == 3.5` (double division by `steps.length`).

## Code analysis

- `lib/core/services/answer_validation_service.dart:215-223` — `_calculateStepScore`; the buggy return at line 222.
- `lib/core/services/answer_validation_service.dart:199-203` — `validateWithEvaluation` routes `EvaluationType.stepBased` evaluations here.
- `test/core/services/answer_validation_service_test.dart:301-312` — the only step-based test asserts `isCorrect` (true), not the score, so the halved score goes undetected.

## Suggested approach

Change line 222 to `return (matchedSteps / steps.length) * totalPoints;` and add a test asserting the score for a non-uniform-points, fully-matched evaluation (e.g. expects 7.0 for points [2.0, 5.0]).
