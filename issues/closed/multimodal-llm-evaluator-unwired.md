# Multimodal LLM Evaluator Unwired, Rich Types Never Auto-Grade
Status: claimed by opencode-agent at 2026-10-12T17:35:04Z

**Severity:** critical
**Affected area:** Practice — Graph/File/Audio Evaluation
**Reported by:** codebase audit

## Description

`LlmAnswerEvaluator` exists to fix static-validation gaps for rich answer
types, but its multimodal client and transcription service are `Unavailable*`
stubs that always fail. Graph/file/audio answers can never auto-grade and
always fall to manual review.

## Steps to reproduce

1. Submit a graph drawing, file upload, or audio answer.
2. Observe result is always `needsManualReview:true`, never an auto-grade.

## Expected behavior

A real `MultimodalLlmClient` (vision + file + audio) and transcription
service configured per provider; graceful degradation only when truly
unconfigured.

## Actual behavior

- `UnavailableMultimodalLlmClient.evaluate()` → always `Result.failure('Multimodal LLM client is not configured')`.
- `UnavailableTranscriptionService.transcribe()` → always failure.
- `evaluateGraphDrawing/FileUpload/Audio` → `_manualReview()` (`isCorrect:false`).

## Code analysis

- `lib/core/services/llm_answer_evaluator.dart:53-70` — `Unavailable*` stubs.
- No real `MultimodalLlmClient` implementation found in repo.
- `lib/core/services/vision_interpretation_service.dart` only wraps OCR text (separate issue).

## Suggested approach

1. Implement provider-backed multimodal client (OpenRouter/OpenAI vision + audio transcription).
2. Wire via Riverpod config; keep `Unavailable*` only for missing-keys path with clear UX.
3. Add retry + schema-validated score parsing; never half-credit on parse failure (see exercise-evaluator issue).
4. Integration tests with recorded multimodal fixtures.
