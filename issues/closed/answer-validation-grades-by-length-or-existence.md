# Answer Validation Grades by Length or Existence

**Severity:** critical
**Affected area:** Practice, Teaching — Answer Grading / Mastery Metrics
**Reported by:** codebase audit

## Description

Static validators mark answers correct based on length or non-emptiness,
not correctness. This corrupts mastery/accuracy metrics that drive adaptive
practice, weak-topic detection, and spaced repetition.

## Steps to reproduce

1. Submit an essay with 51 chars of gibberish → marked correct.
2. Submit any non-empty canvas drawing / file upload / audio recording → marked correct.
3. Check mastery snapshot — false mastery recorded via `MasteryRecorder`.

## Expected behavior

Type-aware validation: symbolic math equivalence, step coverage against
markschemes, LLM/multimodal grading for essay/canvas/graph/file/audio with
`needsManualReview` fallback — never auto-pass on non-empty.

## Actual behavior

- Essay: `length > 50 => isCorrect:true`.
- Canvas/graph: any non-empty drawing => `true`.
- File/audio: any non-empty string => `true`.
- Math normalize: only `replace(' ','')` + `x->*`, no symbolic equivalence.

## Code analysis

- `lib/core/services/answer_validation_service.dart:481-495` — `validateEssayAnswer`.
- `lib/core/services/answer_validation_service.dart:497-508` — `validateCanvasDrawing`.
- `lib/core/services/answer_validation_service.dart:527-547` — `validateGraphDrawing` (non-empty => true).
- `lib/core/services/answer_validation_service.dart:549-563` — `validateFileUpload`/`validateAudioRecording`.
- `lib/core/services/answer_validation_service.dart:477-479` — `_normalizeMathExpression`.
- `lib/core/services/answer_validation_service.dart:518-520` — step check is raw substring `contains`.

## Suggested approach

1. Math: symbolic/numeric equivalence (parse + evaluate, tolerance, algebraic forms).
2. Steps: normalized token coverage per step with partial credit, not `every(contains)`.
3. Essay/canvas/graph/file/audio: route to `LlmAnswerEvaluator`/multimodal client; default to `needsManualReview:false-correct` when unconfigured, never auto-true.
4. Backfill/migrate inflated mastery records; add regression tests with gibberish inputs.
