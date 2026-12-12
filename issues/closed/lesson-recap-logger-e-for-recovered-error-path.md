# `LessonRecapService.generateAndStoreRecap` logs a fully-recovered exception with `_logger.e()` (should be `.w()`)
Status: claimed by ling-agent at 2026-10-11T19:54:49Z

## Severity
Low — log-level convention violation; no user-facing impact, but misclassifies a recovered/expected error path as "requires immediate investigation".

## Affected area
Teaching — `lib/features/teaching/services/lesson_recap_service.dart` (`generateAndStoreRecap` outer `catch`)

## Description
AGENTS.md Logger Conventions: *"`.e()` should only be used for unexpected exceptions that require immediate investigation; `.w()` should be used for caught exceptions in expected error paths (e.g., box not open, item not found)."*

The outer `catch` of `generateAndStoreRecap` logs the caught exception at `_logger.e(...)` (line 196) and then **fully recovers**: it derives a fallback recap, persists it, and returns `Result.success(fallback)` (lines 197-201). The method's own doc comment states the intent that "a recap is always produced and stored" — so this is an expected, handled error path, not unexpected-crash territory.

The inconsistency is visible within the same method: the **inner** `catch` (the fallback-save failure path) correctly uses `_logger.w(...)` at line 203. Logging the recovered-from outer exception at `.e()` while logging the more-severe inner (unrecovered) failure at `.w()` inverts the convention.

This is the same violation class as the open `question-variant-service-logger-e-for-handled-errors.md` (which files `_logger.e()` in catch blocks that convert to `Result.failure`), but in a different, un-filed file — and here the path is even clearly "handled" because it returns `Result.success`.

## Steps to reproduce
1. Force an exception inside the `try` of `generateAndStoreRecap` (e.g. an LLM transport error that throws rather than returning `Result.failure`, or a malformed recap payload that makes `_parseRecapJson`/`_buildFromJson` throw).
2. Observe the log: the caught, recovered-from exception is logged at `.e()` (error) at line 196, even though the method then derives a fallback, saves it, and returns success.
3. Compare with the inner `catch` at line 203, which logs the (unrecovered) fallback-save failure at `.w()`.

**Expected vs Actual**

- **Expected:** `.w()` for the caught exception in this expected/recovered error path (matching line 203 and the AGENTS.md rule).
- **Actual:** `.e()` at line 196.

## Code analysis
- `lib/features/teaching/services/lesson_recap_service.dart:195-206` — outer `catch (e)`:
  - `:196` `_logger.e('Unexpected error generating lesson recap', e);`
  - `:197-200` derives a fallback recap (`_deriveFallbackRecap`) and `await _repository.saveRecap(fallback);`
  - `:201` `return Result.success(fallback);` — the exception is fully recovered from.
- `lib/features/teaching/services/lesson_recap_service.dart:202-205` — inner `catch (storeErr, stackTrace)` correctly uses `_logger.w('Failed to generate and store lesson recap', ...)` and returns `Result.failure(...)`.
- `lib/features/teaching/services/lesson_recap_service.dart:155` — doc comment: "...no usable JSON, so a recap is always produced and stored", confirming recovery is the intended behavior.
- `lib/features/teaching/services/lesson_recap_service.dart:184-188` — the LLM `Result.failure` path already uses `_logger.w(...)`, so `.w()` is the established level for anticipated failures in this file.
- AGENTS.md "Logger Conventions": `.e()` only for unexpected exceptions requiring investigation; `.w()` for caught exceptions in expected error paths.

## Suggested approach
Change `_logger.e(...)` → `_logger.w(...)` at line 196 (keep the descriptive message and the exception). Reserve `.e()` for genuinely unexpected, unhandled exceptions. No behavioral change beyond the log level; an existing/extended unit test that triggers the outer catch can assert the fallback recap is returned as success.
