# Logger: inline instantiation in OnboardingStorage violates static-final convention

## Severity
Medium — Convention violation (no direct runtime crash, but creates per-call Logger instances)

## Affected area
- `lib/features/onboarding/services/onboarding_storage.dart` line 53

## Description
The `InMemoryOnboardingStorage.getBool()` method creates a Logger instance inline at call site instead of using a class-level `static final` field:

```dart
// Line 53 (inside InMemoryOnboardingStorage.getBool):
const Logger('InMemoryOnboardingStorage').w('Non-boolean value for key $key: $value');
```

This directly violates the AGENTS.md Logger convention which states:
> "All Logger instances must be `static final` at class level."
> "Inline `const Logger('Name').e(...)` is forbidden."

Compare to the sibling class `HiveOnboardingStorage` in the same file which correctly uses:
```dart
class HiveOnboardingStorage implements OnboardingStorage {
  static final _logger = const Logger('HiveOnboardingStorage');  // Line 11 - correct
```

## Steps to reproduce
Not applicable — this is a code quality/convention issue visible in source inspection. However, the impact is:
1. Every call to `InMemoryOnboardingStorage.getBool()` with a non-boolean value creates a new Logger instance.
2. The inline Logger uses name `'InMemoryOnboardingStorage'` which conflicts with `HiveOnboardingStorage`'s logger name `'HiveOnboardingStorage'` — these are similar names but distinct loggers that could cause confusion in logs.

## Expected vs Actual
| | Expected | Actual |
|---|---|---|
| Logger declaration | `static final Logger _logger = const Logger('...');` at class level | Inline `const Logger('...').w(...)` inside a method body |

## Code analysis
- AGENTS.md line 67: "Inline `const Logger('Name').e(...)` is forbidden."
- The file already has one correct pattern (`HiveOnboardingStorage` at line 11) proving the author knows the convention — this appears to be an oversight when adding `InMemoryOnboardingStorage`.
- All other files in the codebase use either `static final Logger _logger` at class level or accept top-level `final Logger` for file-scoped providers (which cannot use `static`).

## Suggested approach
Add a static final Logger field to `InMemoryOnboardingStorage`:
```dart
class InMemoryOnboardingStorage implements OnboardingStorage {
  static final _logger = const Logger('InMemoryOnboardingStorage');
  
  @override
  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    ...
    if (value != null) {
      _logger.w('Non-boolean value for key $key: $value');  // Use the static field
    }
    ...
  }
}
```
