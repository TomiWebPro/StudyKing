# `IdleExecutor.runPrep` throws from a public API instead of returning `Result`

Status: claimed by sk-fixer-5h at 2026-12-13T23:37:07Z
## Severity
Critical — every deferred prep-task failure becomes an unhandled async throw.

## Audit source
Read-only code audit, error handling (Dec 2026).

## Affected area
`lib/core/services/llm_agent/idle_executor.dart:61-65`.

## Description
```dart
static Future<void> runPrep(Future<Map<String, dynamic>> Function() task) async { ...
  ... throw Exception(result['error'] ?? ...);
}
```

A public method doing I/O-ish work (executes a prep tool result) returns raw `Future<void>` and throws on the expected failure path (`success != true`). This violates both conventions at once (public service methods must return `Result<T>`; `throw` only in private helpers/startup config). Callers get an unhandled async exception instead of a `Result.failure` they can branch on.

## How to resolve
1. Change signature to `static Future<Result<void>> runPrep(...)`.
2. `return Result.failure(...)` on `success != true`; `return Result.success(null)` on success.
3. Update callers to check the `Result` (log `.w` + degrade, per the prep-task path).
4. Add a test: failing prep task returns failure (does not throw).

## Acceptance criteria
- [ ] No `throw` in `idle_executor.dart` public API; signature returns `Future<Result<void>>`.
- [ ] New/updated tests cover success + failure paths.
- [ ] `flutter analyze` clean.

## Related findings
`rethrow-inside-result-capture-session-and-exam`.
