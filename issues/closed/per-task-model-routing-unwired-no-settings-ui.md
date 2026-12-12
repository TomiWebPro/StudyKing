# Per-Task Model Routing Shipped but Unwired, No Settings UI
Status: claimed by opencode-issue-fixer at 2026-10-12T15:09:06Z

**Severity:** major
**Affected area:** Core — LLM Cost/Quality Routing
**Reported by:** codebase audit

## Description

Closed `model-routing-per-task-smart-model-selection` shipped `ModelRouter`
+ `TaskModelConfig`, but only tutor/mentor/evaluation call `resolve()`.
Ingestion, transcription, flashcards still take single `selectedModelProvider`.
No Settings UI to edit per-task IDs; cost-per-task tracking unwired to display.

## Steps to reproduce

1. Try to set a cheap model for classification/background → no UI exists.
2. Grep `taskModel|modelRouter` in `features/settings` → zero hits.
3. Run ingestion → uses global selected model, ignores task config.

## Expected behavior

All LLM call sites resolve per-task models; Settings editor for per-task IDs;
cost-per-task visible; local-background policy honored or explained.

## Actual behavior

- Callers: only `teaching_providers` (tutor/evaluation/summarization) + `mentor_providers` (mentor).
- `transcription/background/classification/generation` types have no callers.
- `useLocalForBackground` warns + falls back unless Ollama.
- `getTotalCostPerTaskType` exists; settings shows only `getTotalTokensPerFeature`.

## Code analysis

- `lib/core/services/llm/model_router.dart:172-303` — router real.
- `lib/core/providers/llm_providers.dart:36-54` — config providers.
- `lib/features/ingestion/providers/ingestion_providers.dart:30,54,105` — single modelId.
- `lib/core/services/llm/llm_usage_meter.dart:153-171`, `settings_screen.dart:1627`.

## Suggested approach

1. Migrate all call sites to `resolve()`; add missing task types.
2. Settings per-task model editor + validation + test-call.
3. Surface cost-per-task; document local-background policy.
4. Update `docs/core/llm-integration.md` + `docs/features/settings.md` (currently omit router/cache/OCR).
