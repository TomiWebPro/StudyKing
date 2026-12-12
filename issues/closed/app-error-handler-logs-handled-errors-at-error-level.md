# AppErrorHandler logs every handled error at error level with a stack trace
Status: claimed by ling-agent at 2026-10-12T04:24:07Z

## Severity
Low — convention violation (AGENTS.md Logger Conventions): every caught, gracefully-handled error routed through `AppErrorHandler` is logged with `logger.e(..., StackTrace.current)`, flooding error-level logs for expected error paths that only need `.w()`.

## Affected area
Core — `lib/core/errors/handlers.dart` (`_logError`, called from `handleError`, `safely`, `safelySync`).

## Description
AGENTS.md Logger Conventions state: *".e() should only be used for unexpected exceptions that require immediate investigation; .w() should be used for caught exceptions in expected error paths (e.g. box not open, item not found)."*

`AppErrorHandler._logError` unconditionally logs at `.e()` with a stack trace:

```dart
static void _logError(Object error, String context) {
  logger.e('[$context] Error: $error', StackTrace.current);
}
```

It is called from `handleError` (line 30), which is the standard handler used by `safely`/`safelySync` (lines 129, 143) — helpers whose entire purpose is to catch **expected** exceptions and continue with a `defaultValue`. So every handled, expected failure (offline "Questions Load", a missing box, a failed retry-able fetch) is logged at error level with a stack trace as if it required immediate investigation, even though the UI gracefully shows a SnackBar with a retry action.

This is the same violation class as the open `question-variant-service-logger-e-for-handled-errors` issue, but in the core error handler, so it applies app-wide to every `AppErrorHandler.handleError` / `safely` / `safelySync` caller.

## Steps to reproduce
1. Trigger any handled error that goes through `AppErrorHandler` (e.g. a failed question load that shows the retry SnackBar in `practice_session_screen.dart`).
2. Check the debug log: the error appears at **error** level (`e`) with a `StackTrace.current`, indistinguishable from a crash-worthy unexpected exception.

**Expected vs Actual**

- **Expected:** handled/expected error paths log with `_logger.w(...)` (no stack trace, or a truncated one); `.e()` reserved for unexpected exceptions.
- **Actual:** all handled errors log at `.e()` with a full stack trace.

## Code analysis
- `lib/core/errors/handlers.dart:156-158` — `_logError` uses `logger.e('[$context] Error: $error', StackTrace.current)`.
- `lib/core/errors/handlers.dart:23-34` — `handleError` calls `_logError` for every error, then shows a graceful SnackBar/retry UI (`_showErrorUI`).
- `lib/core/errors/handlers.dart:120-146` — `safely` / `safelySync` route every caught (expected) exception to `handleError`.
- `AGENTS.md` → "Logger Conventions" — `.e()` only for unexpected exceptions; `.w()` for caught exceptions in expected error paths.

## Suggested approach
Downgrade the log level for handled errors — e.g. change `_logError` to `logger.w('[$context] Error: $error')` (no stack trace), or add a `Severity`/`isUnexpected` parameter so `safely`/`safelySync` call sites log at `.w()` while genuinely unexpected paths keep `.e()`. Update the existing `AppErrorHandler` tests that assert on `logger.e` if any.
