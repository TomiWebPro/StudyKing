# QuestionVariantService uses `_logger.e()` for caught-and-handled exceptions (should be `.w()`)
Status: claimed by ling-issue-fixer at 2026-10-11T21:52:54Z

## Severity
Low — log-level convention violation; no user-facing impact, but misclassifies expected error paths as "requires immediate investigation".

## Affected area
Questions — `lib/features/questions/services/question_variant_service.dart` (`generateVariants`, `selectVariantForRetry`, `getVariantFamily` catch blocks).

## Description
AGENTS.md Logger Conventions: *"`.e()` should only be used for unexpected exceptions that require immediate investigation; `.w()` should be used for caught exceptions in expected error paths (e.g., box not open, item not found)."*

Three catch blocks log with `.e()` and then convert the exception into a `Result.failure(...)` that callers handle gracefully — i.e. these are **expected, handled error paths**, not unexpected-crash territory:

- `generateVariants` catch (`question_variant_service.dart:129-132`): `_logger.e('Unexpected error generating variants for ${source.id}', e); return Result.failure('QuestionVariantService.generateVariants: $e');`
- `selectVariantForRetry` catch (`:164-167`): `_logger.e('Unexpected error selecting retry variant for ${question.id}', e); return Result.failure('QuestionVariantService.selectVariantForRetry: $e');`
- `getVariantFamily` catch (`:180-183`): `_logger.e('Unexpected error loading variant family for ${question.id}', e); return Result.failure('QuestionVariantService.getVariantFamily: $e');`

The failures here are anticipated (LLM network/rate-limit/malformed-output errors, Hive box-not-open, missing linked variants) and are surfaced as `Result.failure` — the same file already uses `.w()` for its other catches (`:123` source-save failure, `:159` missing linked variant), so `.e()` here is inconsistent with both the convention and the surrounding code.

## Steps to reproduce
1. Make the questions Hive box unavailable (or force an LLM error) and call `generateVariants` / `selectVariantForRetry` / `getVariantFamily`.
2. Observe the log level: the caught, gracefully-handled exception is logged at `.e()` (error) instead of `.w()` (warning).

**Expected vs Actual**

- **Expected:** `.w()` for these caught exceptions in expected error paths (matching `:123`/`:159` and the AGENTS.md rule).
- **Actual:** `.e()` at `:130`, `:165`, `:181`.

## Code analysis
- `lib/features/questions/services/question_variant_service.dart:130` — `.e()` in `generateVariants` catch (returns `Result.failure`).
- `lib/features/questions/services/question_variant_service.dart:165` — `.e()` in `selectVariantForRetry` catch (returns `Result.failure`).
- `lib/features/questions/services/question_variant_service.dart:181` — `.e()` in `getVariantFamily` catch (returns `Result.failure`).
- `lib/features/questions/services/question_variant_service.dart:123,159` — the same file correctly uses `.w()` for other caught/handled paths.
- AGENTS.md "Logger Conventions": `.e()` only for unexpected exceptions requiring investigation; `.w()` for caught exceptions in expected error paths.

## Suggested approach
Change `_logger.e(...)` → `_logger.w(...)` at lines 130, 165, and 181 (keep the descriptive message and the exception). Reserve `.e()` for genuinely unexpected, unhandled exceptions. No behavioral change beyond the log level; add/extend a unit test that triggers each catch and asserts the failure is returned (and optionally that the logger is called at warning level).
