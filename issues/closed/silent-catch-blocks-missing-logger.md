# Silent catch blocks without logging across multiple widget/provider files

## Severity
Medium — Exception stacks are silently swallowed, making it impossible to diagnose why data fails to load. Callers see empty lists instead of error messages and cannot distinguish between "no data" and "storage failure."

## Affected area
- `lib/features/subjects/presentation/widgets/subject_history_tab.dart` line 31–32
- `lib/features/subjects/presentation/widgets/subject_lessons_tab.dart` line 32–33
- `lib/features/planner/providers/planner_providers.dart` lines 236–237 (method: `getMissedLessons`)
- `lib/features/planner/providers/planner_providers.dart` lines 245–246 (method: `dismissAllMissed`)
- `lib/features/practice/presentation/screens/practice_screen.dart` line 720–721 (method: `_getAllSources`)

## Description
Multiple catch blocks throughout the codebase return empty collections or set UI state without ever logging the caught exception via a `Logger`. This violates the AGENTS.md convention which states:

> **"Empty `catch (_) {}` blocks are forbidden. Every catch must log the error with a descriptive message."**

In widget-level code that cannot naturally hold a class-level `static final Logger`, the fix is to either:
1. Add a file-scoped `final _logger = const Logger('...');` variable at the top of the Dart file.
2. Use `debugPrint()` for non-production logging if a file-scoped Logger feels overkill.

The following specific catch blocks were identified:

### subject_history_tab.dart (line 31–32)
```dart
Future<List<Session>> loadSessions() async {
  try {
    final result = await sessionRepo.getAll();
    ...
  } catch (e) {
    return [];          // <-- silently swallows; no logger import, no debugPrint
  }
}
```

### subject_lessons_tab.dart (line 32–33)
```dart
Future<List<Lesson>> loadLessons() async {
  try {
    final lessonsResult = await lessonRepo.getAll();
    ...
  } catch (e) {
    return [];          // <-- silently swallows; no logger import, no debugPrint
  }
}
```

### planner_providers.dart — getMissedLessons (lines 236–237)
```dart
Future<List<Session>> getMissedLessons() async {
  try {
    final result = await _service.getMissedLessons();
    return result.data ?? [];
  } catch (e) {
    return [];          // <-- silently swallows; _logger is available but unused here
  }
}
```

### planner_providers.dart — dismissAllMissed (lines 245–246)
```dart
Future<void> dismissAllMissed(AppLocalizations l10n) async {
  try {
    await _service.dismissAllMissed();
    state = state.copyWith(successMessage: l10n.missedDismissed);
  } catch (e) {
    state = state.copyWith(error: l10n.failedToDismissMissed);
    // <-- UI shows error state, BUT the exception itself is never logged.
    // Production debugging loses the stack trace entirely.
  }
}
```

### practice_screen.dart — _getAllSources (lines 720–721)
```dart
Future<List<Source>> _getAllSources() async {
  try {
    final repo = SourceRepository();
    await repo.init();
    final result = await repo.getAll();
    return result.data ?? [];
  } catch (e) {
    return [];          // <-- silently swallows; _logger IS defined at class level
                           //         (line 59) but this catch does not use it
  }
}
```

## Steps to reproduce
Not applicable — this is a code quality/convention issue visible in source inspection. However, behavioral impact:

1. Open the Subject History or Subject Lessons tab when Hive storage is corrupt/unavailable.
2. The tab displays "no data" / empty list instead of surfacing any diagnostic info.
3. No error appears in logs — developer has no way to know whether the empty result means "truly no sessions" vs "Hive box failed to open."

For `planner_providers.dart` / `practice_screen.dart`: same pattern — if the underlying service or repository throws (e.g., network timeout, corrupted storage), callers receive `[]` with zero visibility into the failure.

## Expected vs Actual

| | Expected | Actual |
|---|---|---|
| Catch block behavior | Log the exception with `_logger.w('...', e)` (or `_logger.e(...)` for unexpected exceptions) before returning/falling back | No logging occurs; exceptions are dropped entirely |
| Debuggability | Developer sees error in logs with stack trace and context | Only symptom is silent empty data; root cause invisible |

## Code analysis
- **AGENTS.md line 65**: "Empty `catch (_) {}` blocks are forbidden. Every catch must show the error with a descriptive message."
- Five distinct call sites across three feature areas (Subjects, Planner, Practice) share this exact anti-pattern.
- Some files (`planner_providers.dart`, `practice_screen.dart`) already define class-level `static final Logger _logger` fields — these can simply be reused in the catch blocks.
- Widget files (`subject_history_tab.dart`, `subject_lessons_tab.dart`) have no logger at all and need either a file-scoped `final _logger = const Logger('...')` or a `debugPrint()` fallback.
- Existing closed issue `scanner-catch-blocks-without-logging.md` addressed repository-level catches that returned `Result.failure` without logging. It did NOT cover widget-level or provider-level catches that silently return fallback values like `[]`. These remain unfixed.

## Suggested approach

For each affected file, add appropriate logging inside the catch block:

```dart
// subject_history_tab.dart — add file-scoped logger:
import 'package:studyking/core/utils/logger.dart';
final _logger = const Logger('SubjectHistoryTab');

// Then inside catch:
catch (e) {
  _logger.w('Failed to load subject sessions', e);
  return [];
}
```

```dart
// planner_providers.dart — reuse existing _logger:
} catch (e) {
  _logger.w('Failed to load missed lessons', e);
  return [];
}
```

```dart
// practice_screen.dart — reuse existing class-level _logger:
} catch (e) {
  _logger.w('Failed to load sources for practice screen', e);
  return [];
}
```

After fixing, run `flutter analyze` and ensure no new warnings appear. If tests exist for the affected widgets/providers, they should still pass since the logging change is additive and does not alter control flow.
