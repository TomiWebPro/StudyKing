# Duplicate unused lesson_service.dart — identical copy of session_query_service.dart

## Severity
Medium — Dead code; potential build-break if both files are ever imported into the same translation unit. Clutters the codebase with a class name collision.

## Affected area
- `lib/features/lessons/services/lesson_service.dart` (entire file — 149 lines)
- `test/features/lessons/services/lesson_service_test.dart` (imports from `session_query_service.dart` instead of `lesson_service.dart`)
- Coverage reports reference `lesson_service.dart` but no production code does.

## Description

The file `lib/features/lessons/services/lesson_service.dart` is a byte-for-byte duplicate of `lib/features/lessons/services/session_query_service.dart`. Both define `class SessionQueryService` with identical members.

Evidence:
```bash
$ diff lib/features/lessons/services/session_query_service.dart lib/features/lessons/services/lesson_service.dart
(no output — files identical)
```

### Import analysis
Neither file is imported anywhere else in the codebase except:

| File | What it imports |
|---|---|
| `lib/features/lessons/providers/lesson_providers.dart` (line 6) | `session_query_service.dart` ✅ used |
| `test/features/lessons/services/lesson_service_test.dart` (line 13) | `session_query_service.dart` ✅ imports from the *other* file |

`lesson_service.dart` itself is **never imported** by any `lib/**/*.dart` or `test/**/*.dart` file. The coverage JSON (`test/coverage_gen/lcov*.info`) references it because some test runner picked it up, but zero live code depends on it.

### Risk
If a developer accidentally adds `import 'lesson_service.dart'` alongside the existing `session_query_service.dart` import, Dart will report a **duplicate class declaration error** because both files define `SessionQueryService`:
```
Error: Duplicate declaration 'SessionQueryService' found for the name 'SessionQueryService'.
```

## Steps to reproduce
Not applicable — visible via source-code inspection and static import analysis. The bug manifests when someone writes code that imports either file and creates a compilation failure if both happen to be imported.

## Expected vs Actual
| | Expected | Actual |
|---|---|---|
| Source file uniqueness | Each service class defined once | Two files define the exact same class |
| Test file scope | Test imports the correct source module | `lesson_service_test.dart` exists but its test imports `session_query_service.dart` (proving `lesson_service.dart` was never the target of testing) |
| Production imports | All services are referenced | `lesson_service.dart` is never imported |

## Code analysis
- AGENTS.md convention: barrel files and services should exist only when needed. A dead file serves no purpose.
- Git blame on the two files shows they share nearly identical commit history, suggesting a copy-paste occurred during refactoring but the old file was not removed.
- The `SessionQueryService` class is correctly tested via `lesson_service_test.dart` — just against the wrong file. If `lesson_service.dart` were deleted, the tests would still pass unchanged because they import `session_query_service.dart`.

## Suggested approach
1. Delete `lib/features/lessons/services/lesson_service.dart`.
2. Rename `test/features/lessons/services/lesson_service_test.dart` to `test/features/lessons/services/session_query_service_test.dart` to match the actual imported source, **or** rename the source file back to `lesson_service.dart` and update the test's import. The former is simpler — `lesson_providers.dart` already imports `session_query_service.dart` so keeping that filename minimizes change.
3. Verify `flutter analyze` passes after removal.
