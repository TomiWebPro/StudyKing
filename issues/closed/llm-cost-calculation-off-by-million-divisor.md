# LLM cost calculation is 1,000,000× too small — cost tracking shows ~$0.0000

**Severity:** major
**Affected area:** Core / Settings / LLM Tasks — `lib/core/constants/token_pricing_config.dart`, `lib/features/settings/data/models/settings_model.dart`, `lib/core/services/llm_usage_meter.dart`, `lib/core/services/llm/llm_chat_service.dart`; displayed in `lib/features/settings/presentation/settings_screen.dart` and `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart`
**Reported by:** codebase audit

## Description

`TokenPricingConfig.calculateTotalCost` divides each term by `divisor` (1,000,000) even though the price fields are **per-token** prices: the fields are named `inputCostPerToken` / `outputCostPerToken` / `cachedInputCostPerToken` and default to `0.000006` / `0.0000024` / `0.000005` — i.e. $6 / $2.40 / $5 per million tokens, the standard per-token representation (matching the raw `pricing.prompt` strings returned by OpenRouter and stored in `AiModel.pricing`). Dividing an already-per-token product by 1,000,000 makes every computed cost 10⁶× too small.

Concrete example with the default config: `calculateTotalCost(1_000_000, 500_000, 200_000)` returns `((200000*0.000005) + (1000000*0.000006) + (500000*0.0000024)) / 1000000` = `(1.0 + 6.0 + 1.2) / 1e6` = **$0.0000082**, when the real cost is **$7.20**. The dedicated unit test `test/core/constants/token_pricing_config_test.dart` asserts the (buggy) formula verbatim, so it passes while encoding the wrong magnitude; its "large values" test only asserts `greaterThan(0)` and so cannot catch the 10⁶× error.

This is the only active cost path in production: `setModelPricing` is never called in `lib/`, so the `ModelPrice`/`DynamicModel.calculateCost` path is effectively unused, and all real cost figures flow through `TokenPricingConfig`.

## Steps to reproduce

1. Run any LLM feature (tutor message, evaluation, generation) so a usage record is written with real token counts.
2. Open Settings → the "Total Cost" row (and the token-usage summary dialog) — it shows `$0.0000` / near-zero regardless of usage.
3. Open the LLM Task Manager portal — the "Total Cost" stat and per-task costs show `$0.0000`.
4. Inspect persisted `llmUsageRecords` in Hive: each record's `cost` is ~1e-9 scale instead of cents.

## Expected vs Actual

- **Expected:** costs computed as `tokens × perTokenPrice` (e.g. 1M input + 0.5M output tokens ≈ $7.20 at the default prices); the Settings/Task-Manager totals reflect realistic dollar amounts.
- **Actual:** every cost is 1,000,000× too small, so all user-facing cost displays read ~$0.0000 and the persisted `LlmUsageRecord.cost` / `LlmTask.estimatedCost` values are meaningless.

## Code analysis

- `lib/core/constants/token_pricing_config.dart:3-19` — fields are per-token (`inputCostPerToken = 0.000006`, etc.) but `calculateTotalCost` computes `(tokens * price) / divisor` with `divisor = 1000000`, double-scaling by 10⁶.
- `lib/features/settings/data/models/settings_model.dart:88-92` — `UsageRecord.fromUsage` parses raw `prompt_tokens`/`completion_tokens` counts and calls `UsageRecord.calculateTotalCost` → the same 10⁶× error is baked into every `UsageRecord.totalCost`.
- `lib/features/settings/data/models/settings_model.dart:109-113` — `UsageRecord.pricingConfig` / `calculateTotalCost` delegate to the buggy config.
- `lib/core/services/llm_usage_meter.dart:88-98` — `LlmUsageMeter.recordUsage` stores `cost = pricing.calculateTotalCost(inputTokens, outputTokens, 0)` and persists it to Hive (`_saveToBox`); `getTotalCost()` (lines 145-147) sums the wrong values.
- `lib/core/services/llm/llm_chat_service.dart:490-493` — `_completeTask` sets `LlmTask.estimatedCost` from `UsageRecord.calculateTotalCost` when no explicit cost is passed.
- Display sites that render the wrong values: `lib/features/settings/presentation/settings_screen.dart:385` (Total Cost row), `:1631,1646` (token-usage summary dialog), `lib/features/llm_tasks/presentation/llm_task_manager_screen.dart:149-150,187,206,355` (portal cost stats).
- Contrast: `lib/features/settings/data/models/llm_models.dart:76-80` (`DynamicModel.calculateCost`) divides by 1,000,000 too, but there `ModelPrice.inputPrice` is expected to be a **per-million** price — the two cost paths assume incompatible units, confirming the `TokenPricingConfig` fields/defaults (per-token) and its `/ divisor` cannot both be right.

## Suggested approach

1. Make the units consistent. Preferred: since the fields are named and defaulted as **per-token** prices (and match OpenRouter's raw per-token strings), remove the `/ divisor` from `calculateTotalCost` so cost = `tokens × perTokenPrice`.
2. If instead the intent was per-million prices (like `ModelPrice`), rename the fields (e.g. `inputCostPerMillion`) and change the defaults to `6.0` / `5.0` / `2.4` — but do not keep per-token-named fields with per-token defaults AND a `/ 1e6` division.
3. Update `test/core/constants/token_pricing_config_test.dart` to assert the corrected magnitude (e.g. `calculateTotalCost(1000000, 0, 0)` ≈ `6.0`), and add an assertion that a realistic token count yields a cents-scale value so this regression is caught.
4. Verify with `flutter analyze` (must stay clean) and the usage-meter / settings / llm-task tests.
