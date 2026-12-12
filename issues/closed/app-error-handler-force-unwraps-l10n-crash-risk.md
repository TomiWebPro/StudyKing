# AppErrorHandler force-unwraps AppLocalizations.of(context)! — the error handler itself can crash on a null l10n

## Severity
Medium — the app's central error handler (`handleError` / `safely` / `safelySync`) force-unwraps `AppLocalizations.of(context)!` in two places. If it is invoked with a context that has no `AppLocalizations` ancestor (early startup, a router/global error, or a context captured during route teardown), the `!` throws a null FlutterError — turning a recoverable error into an unhandled crash in the one component that must never crash. Violates the l10n fallback convention in AGENTS.md.

## Affected area
Core errors — `lib/core/errors/handlers.dart` (`handleError` line 31, `_showErrorUI` line 42). Sibling error utility `lib/core/utils/error_boundary.dart` already follows the required `l10n?.key ?? 'English fallback'` pattern.

## Description
AGENTS.md (l10n Null-Coalesce Fallback Pattern): *"Widgets and utilities that run before `AppLocalizations` is guaranteed to be available should use the `l10n?.key ?? 'English fallback'` pattern. This ensures graceful degradation during startup screens or error states. Core files using this pattern: ... `lib/core/utils/error_boundary.dart` (error messages, retry label) ... When extending these, keep the fallback pattern to avoid crashes during early startup."*

`error_boundary.dart` complies, but the parallel error utility `handlers.dart` does not:

```dart
static Future<void> handleError(BuildContext context, Object error, String contextName,
    {bool retry = false, void Function()? retryCallback}) async {
  _logError(error, contextName);
  final l10n = AppLocalizations.of(context)!;          // line 31 — force-unwrap
  final exception = convertToAppException(error, l10n);
  _showErrorUI(context, exception, retry: retry, retryCallback: retryCallback);
}

static void _showErrorUI(BuildContext context, AppException exception, ...) {
  final l10n = AppLocalizations.of(context)!;          // line 42 — force-unwrap
  ...
}
```

`AppLocalizations.of(context)` returns `null` when the context is not under the `MaterialApp`'s localization delegate (e.g., a context from a disposed/unmounted subtree, a navigator-level error, or before the first frame). The `!` then throws, so `handleError` — which `safely`/`safelySync` route every caught exception to — can itself throw, crashing the error path instead of showing the graceful SnackBar/retry UI.

## Steps to reproduce
1. Call `AppErrorHandler.handleError(context, error, 'X')` (or `AppErrorHandler.safely(context, ...)`) with a `BuildContext` that has no `AppLocalizations` ancestor — e.g., a context captured from a widget after it was popped, or a global/router-level error handler context.
2. Observe: instead of the localized SnackBar/retry UI, a `Null check operator used on a null value` FlutterError is thrown from `handleError`/`_showErrorUI`.

**Expected vs Actual**

- **Expected:** `final l10n = AppLocalizations.of(context);` with `l10n?.key ?? 'English fallback'` for every string (`errorNetworkConnection`, `errorUnexpected`, `retry`, …), mirroring `error_boundary.dart`, so the handler degrades gracefully when l10n is unavailable.
- **Actual:** `AppLocalizations.of(context)!` throws when l10n is null, crashing the error handler.

## Code analysis
- `lib/core/errors/handlers.dart:31` — `final l10n = AppLocalizations.of(context)!;` in `handleError`.
- `lib/core/errors/handlers.dart:42` — `final l10n = AppLocalizations.of(context)!;` in `_showErrorUI`.
- `lib/core/errors/handlers.dart:76-93` — `_getErrorMessage` and `:111-118` `getRetryText` both take a non-null `AppLocalizations`, so the force-unwrap is required to feed them; they would need a fallback string when l10n is null.
- `lib/core/errors/handlers.dart:120-146` — `safely` / `safelySync` route every caught exception to `handleError`, so any null-l10n context reaches the `!`.
- `lib/core/utils/error_boundary.dart` — the sibling error utility that AGENTS.md names as the reference implementation of the `l10n?.key ?? 'English fallback'` pattern.
- Distinct from open `app-error-handler-logs-handled-errors-at-error-level.md`, which covers the `.e()` log level (`:156-158`), not the l10n force-unwrap.

## Suggested approach
Read l10n as nullable and fall back to invariant English strings, e.g.:
```dart
final l10n = AppLocalizations.of(context);
final exception = convertToAppException(error, l10n);
```
and thread a nullable `AppLocalizations?` through `_getErrorMessage` / `getRetryText` / `convertToAppException`, substituting `'StudyKing'`/`'Unexpected error'`/`'Retry'` (or a small const map of English fallbacks) wherever `l10n?.key` is null. Add a widget test that calls `handleError` with a context outside `MaterialApp` localizations and asserts no exception is thrown and a SnackBar is still shown.
