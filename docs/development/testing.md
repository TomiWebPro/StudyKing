# Testing Guide

## Test File Placement

Every source file must have a corresponding test file following these conventions:

| Source Location | Test Location |
|---|---|
| `lib/features/*/services/*.dart` | `test/features/*/services/*_test.dart` |
| `lib/features/*/data/repositories/*.dart` | `test/features/*/data/repositories/*_test.dart` |
| `lib/features/*/data/adapters/*.dart` | `test/features/*/data/adapters/*_test.dart` |
| `lib/features/*/providers/*.dart` | `test/features/*/providers/*_test.dart` |
| `lib/features/*/presentation/*.dart` | `test/features/*/presentation/*_test.dart` |
| `lib/features/*/presentation/widgets/*.dart` | `test/features/*/presentation/widgets/*_test.dart` |
| `lib/features/*/data/models/*.dart` | `test/features/*/data/models/*_test.dart` |
| `lib/core/services/*.dart` | `test/core/services/*_test.dart` |
| `lib/core/providers/*.dart` | `test/core/providers/*_test.dart` |
| `lib/core/utils/*.dart` | `test/core/utils/*_test.dart` |
| `lib/core/data/**/*.dart` | `test/core/data/**/*_test.dart` |

A split suite also satisfies this rule: when a source file is covered by
several focused files (`<base>_<topic>_test.dart`) instead of one mirror
file, any of them counts. Aggregator test files that re-register the same
tests were dropped (#1018), so splitting is the supported shape; the exact
mirror file is still preferred. `scripts/check_test_conventions.sh` enforces
this and reports split coverage as `SPLIT:`. Generated `.g.dart`,
`.freezed.dart`, `.grpc.dart` and `.mocks.dart` files and Dart `part of`
files are excluded; their owning libraries are tested instead. The reviewed
marker-only `LegacyType30` interface is also exempt until it gains behavior.

## Unit vs Widget Tests

| Test Type | Scope | File Rule |
|---|---|---|
| **Unit Tests** | Services, providers, models, repositories | Pure logic, no UI |
| **Widget Tests** | Screens, widgets | UI rendering |

**Keep unit tests and widget tests in separate files** — never mix them in the same file.

## Provider Test Coverage Bar

Every provider test file must include at least one **behavioral assertion** beyond construction checks (`isA<...>()` or `isNotNull`). Acceptable behavioral assertions:

- Verifying dependency wiring via overrides (e.g., a fake repo injected through a provider is used by a downstream service)
- Testing fallback logic (e.g., when a config value is empty, the provider falls back to a default)
- Verifying singleton behavior (same instance across reads)
- Testing that error states are handled gracefully

## Test Patterns

### Fakes (No Mockito/Mocktail)

Use **hand-written fake classes** for dependency stubbing:

```dart
class FakeQuestionRepository implements QuestionRepository {
  final List<Question> _questions = [];

  @override
  Future<Result<List<Question>>> getByTopic(String topicId) async {
    return Result.success(_questions);
  }

  // Override all required methods...
}
```

### ProviderScope with Overrides

For Riverpod provider stubbing in widget tests:

```dart
await tester.pumpWidget(
  ProviderScope(
    overrides: [
      questionRepositoryProvider.overrideWithValue(fakeRepo),
      studentIdServiceProvider.overrideWithValue(fixedStudentId),
    ],
    child: MaterialApp(home: PracticeScreen()),
  ),
);
```

### fixedStudentId

Prefer `fixedStudentId` over `StudentIdService` singleton in widget tests to avoid Hive I/O dependencies.

### Pump and Settle

Use `pumpAndSettle` for widget tests that involve async operations:

```dart
await tester.pumpWidget(widget);
await tester.pumpAndSettle();
```

### NavigatorObserver

Use `NavigatorObserver` for verifying navigation behavior:

```dart
final observer = MockNavigatorObserver();  // or a custom fake
await tester.pumpWidget(
  MaterialApp(
    home: MyScreen(),
    navigatorObservers: [observer],
  ),
);
```

## MentorService Dependencies

When writing tests for `MentorService` or `MentorScreen`, provide these fakes:

| Parameter | Provider | Fake class |
|---|---|---|
| `plannerService` | `plannerServiceProvider` | `FakePlannerService` (override `loadExistingPlan`, `loadRoadmaps`, `loadPendingActions`, `getScheduledLessons`, `checkAdherence`, `hasSchedulingConflict`, `scheduleLesson`) |
| `nudgeRepo` | `mentorEngagementNudgeRepoProvider` | Fake `EngagementNudgeRepository` (override `init`, `create`, `getRecentByStudent`, `getTodayCount`) |
| `sessionRepository` | `mentorSessionRepositoryProvider` | Fake `SessionRepository` (override `getAll`, `getByDate`, `getTodayDurationMs`) |
| `masteryService` | `masteryGraphServiceProvider` | `FakeMasteryGraphService` (override `getWeakTopics`, `getAtRiskQuestions`) |
| `progressTracker` | `mentorProgressTrackerProvider` | `FakeProgressTracker` (override `getOverallStats`, `getRecommendations`, `getBadges`) |

`MentorService.checkWellbeingAndGenerateNudges()` can be called independently for proactive engagement testing.

## Hive in Tests

`flutter_test_config.dart` initialises Hive once per test process with an
isolated temp directory, so a suite that only opens boxes does not need to
call `Hive.init()` itself. A suite that needs its own lifecycle may still
call `Hive.init(<temp dir>)` (typically in `setUpAll`, closed and deleted in
`tearDownAll`) in any test file: there is no `*_hive_test.dart` naming
requirement, because the mirror-test naming rule above applies to
repository/adapter suites too. Hive initialisation must stay
bootstrap-consistent: never point it at a shared or application path
(`Hive.initFlutter()` and literal paths are forbidden in `test/`), so every
suite keeps its own isolated directory.
`scripts/check_test_conventions.sh` enforces this (and the other rules on
this page) in CI.

## Running Tests

```bash
# All tests
flutter test

# With coverage
flutter test --coverage

# Single file
flutter test test/core/utils/string_extensions_test.dart

# Feature subset
flutter test test/features/planner/
```

## Coverage and Test-Quality Gates

`.github/workflows/coverage.yml` runs two gates on top of `flutter test --coverage`:

- **Coverage floor** (`scripts/check_coverage_floor.py`, baseline `scripts/coverage_floor.json`):
  parses `coverage/lcov.info` and fails when line coverage drops below the recorded floor.
  The floor history is a ratchet: entries may only go **up**. Raise it with a dated entry
  after a coverage improvement; never lower it to make a red PR green.
- **Vacuous test assertions** (`scripts/check_test_assertions.py`, baseline
  `scripts/test_assertion_baseline.json`): counts `test`/`testWidgets` blocks whose
  `expect` calls are all construction matchers (`isA<...>()`, `isNotNull`) or which have
  no `expect` at all. The baseline is **shrink-only**: it may only decrease, so a new
  vacuous block fails CI.

`codecov.yml` additionally keeps the Codecov project and patch statuses blocking
(never `informational`), so an upload cannot silently pass a coverage regression.

Both gates are runnable locally from the repo root:

```bash
flutter test --coverage
python3 scripts/check_coverage_floor.py
python3 scripts/check_test_assertions.py
```
