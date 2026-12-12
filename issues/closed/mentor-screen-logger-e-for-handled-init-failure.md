# MentorScreen logs caught, gracefully-handled init failure at `.e()` (should be `.w()`)
Status: claimed by ling-fixer at 2026-10-12T09:26:08Z

## Severity
Low — log-level convention violation (AGENTS.md Logger Conventions); no user-facing impact, but misclassifies an expected, recovered error path as "requires immediate investigation".

## Affected area
Mentor — `lib/features/mentor/presentation/mentor_screen.dart` (`_initializeMentor` catch block, line 168).

## Description
AGENTS.md Logger Conventions: *".e() should only be used for unexpected exceptions that require immediate investigation. .w() should be used for caught exceptions in expected error paths (e.g., box not open, item not found)."*

The mentor initialization catch logs with `.e()` and then **recovers gracefully** — it sets `_initError = true` and shows a localized error message with a retry affordance:

```dart
} catch (e) {
  _logger.e('Mentor initialization failed', e);   // line 168 — .e() on a handled path
  if (mounted) {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _initError = true;
      _isRetrying = false;
      _initErrorMessage = l10n.mentorInitFailedGeneric;
    });
  }
}
```

Initialization failures here are anticipated runtime conditions (Hive box not yet open, transient service errors) that the UI handles with an error state + retry — exactly the "caught exceptions in expected error paths" class that AGENTS.md says must use `.w()`. This is the same violation class as the open `question-variant-service-logger-e-for-handled-errors.md` and `app-error-handler-logs-handled-errors-at-error-level.md` issues, but at an uncovered call site (the existing `lesson-recap-logger-e-for-recovered-error-path.md` covers only `lesson_recap_service.dart:196`).

## Steps to reproduce
1. Make mentor initialization throw (e.g. questions/sessions Hive box not open when `MentorScreen` first builds).
2. Check the debug log: the caught, gracefully-handled exception is logged at **error** level (`_logger.e`) with the exception, indistinguishable from a crash-worthy unexpected error.

**Expected vs Actual**

- **Expected:** `.w('Mentor initialization failed', e)` for this caught exception in an expected, recovered error path (consistent with the AGENTS.md rule and the graceful `_initError` UI).
- **Actual:** `_logger.e(...)` at `mentor_screen.dart:168`.

## Code analysis
- `lib/features/mentor/presentation/mentor_screen.dart:168` — `_logger.e('Mentor initialization failed', e);` inside the catch that sets `_initError` and renders `l10n.mentorInitFailedGeneric` (lines 169-176).
- `lib/features/mentor/presentation/mentor_screen.dart:36` — `_logger` is correctly a `static final Logger` (only the level is wrong).
- AGENTS.md → "Logger Conventions" — `.e()` only for unexpected exceptions requiring investigation; `.w()` for caught exceptions in expected error paths.

## Suggested approach
Change `_logger.e('Mentor initialization failed', e)` → `_logger.w('Mentor initialization failed', e)`. Reserve `.e()` for genuinely unexpected, unhandled exceptions. No behavioral change beyond the log level.
