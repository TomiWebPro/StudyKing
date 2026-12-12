# Exercise Evaluator Awards Half-Credit on Malformed LLM Output

**Severity:** critical
**Affected area:** Teaching — Exercise Grading / Mastery
**Reported by:** codebase audit

## Description

When the evaluator LLM returns malformed JSON, `evaluate()` returns
`Result.success(score:0.5)` with the raw response as feedback. Garbage
becomes 50% credit and corrupts mastery/accuracy metrics.

## Steps to reproduce

1. Force evaluator LLM to return non-JSON (prompt drift / truncation).
2. Observe score 0.5 recorded instead of an error/retry.

## Expected behavior

Schema-validated parse; retry (repair prompt) then `Result.failure` with
logged cause. Never record a score from unparseable output.

## Actual behavior

`jsonDecode` failure → success 0.5.

## Code analysis

- `lib/features/teaching/services/exercise_evaluator.dart:83-91` — catch → success.
- No schema validation, retry, or score calibration.

## Suggested approach

1. Strict schema parse + 1 repair retry; failure propagates as `Result.failure`.
2. Log raw output hash (not full PII) with cause.
3. Tests: malformed/empty/truncated outputs → failure, no mastery write.
