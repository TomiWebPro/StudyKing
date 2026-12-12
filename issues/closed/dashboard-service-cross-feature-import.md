# `dashboard_service.dart` imports `QuestionRepository` from the questions feature — feature→feature architecture violation (failing test)
Status: claimed by ling-fixer at 2026-10-12T04:16:04Z

**Severity:** minor
**Affected area:** Dashboard feature / architecture — `lib/features/dashboard/services/dashboard_service.dart`
**Reported by:** `flutter test test/architecture/architectural_constraints_test.dart`

## Description

AGENTS.md / the architecture contract enforces "no feature imports from other features"
(`test/architecture/architectural_constraints_test.dart`, group *Feature → Feature imports*).
`DashboardService` — a **service** in the dashboard feature — directly imports the
questions feature's repository:

```dart
import 'package:studyking/features/questions/data/repositories/question_repository.dart'; // line 13
```

The feature→-feature allowlist deliberately covers dashboard's **presentation** and
**providers** layers (`lib/features/dashboard/presentation/`,
`lib/features/dashboard/providers/dashboard_data_providers.dart`,
`lib/features/dashboard/providers/dashboard_providers.dart`) but **not**
`lib/features/dashboard/services/`, so this import is a genuine, un-allowed violation.

The repository is only used to (a) default-instantiate it in the constructor
(`questionRepo ?? QuestionRepository()`, lines 48 and 56) and (b) forward it to
`StudyProgressTracker` and call `_questionRepo.init()` (lines 65). The real consumer
is the core `StudyProgressTracker`, which is itself the subject of the companion issue
`study-progress-tracker-core-feature-import.md`.

## Steps to reproduce

1. Run `flutter test test/architecture/architectural_constraints_test.dart`.
2. Observe the *Feature → Feature imports* test fails:

```
Feature-to-feature import violations (1):
  lib/features/dashboard/services/dashboard_service.dart → questions
```

## Expected vs Actual

- **Expected:** the architecture test passes — no dashboard file imports another feature
  unless it is on the allowlist.
- **Actual:** the test is red; `dashboard_service.dart → questions` is reported as the
  only feature→feature violation in the codebase.

## Code analysis

- `lib/features/dashboard/services/dashboard_service.dart:13` — the offending import.
- `lib/features/dashboard/services/dashboard_service.dart:31,40` — `QuestionRepository _questionRepo` field / constructor param (needs the type, hence the import).
- `lib/features/dashboard/services/dashboard_service.dart:48,56` — `questionRepo ?? QuestionRepository()` default instantiation.
- `lib/features/dashboard/services/dashboard_service.dart:65` — `_questionRepo.init()`.
- `test/architecture/architectural_constraints_test.dart:88-131` — the feature→feature rule and its allowlist (dashboard services are absent from it).
- Companion violation (same root dependency): `lib/core/services/study_progress_tracker.dart:8,16`
  imports `features/practice/.../student_attempt_model.dart` and
  `features/questions/.../question_repository.dart` — see
  `study-progress-tracker-core-feature-import.md`.

## Suggested approach

Two options, in order of preference:

1. **Decouple via a core abstraction (preferred).** Define a core-level
   `QuestionLookup`/`TopicResolver` interface in `lib/core/data/repositories/` that
   `QuestionRepository` implements, and have `StudyProgressTracker` depend on the
   interface instead of the concrete feature repository. `DashboardService` then depends
   only on the core interface (or receives the repository via constructor injection
   without instantiating a default), removing the import.
2. **Accept the wiring (minimal).** If dashboard is intentionally an aggregator, add
   `lib/features/dashboard/services/dashboard_service.dart` to the feature→feature
   allowlist with a comment, mirroring how `mentor_service.dart` /
   `tutor_service.dart` are already allowlisted. This makes the test green but keeps
   the coupling, so option 1 is preferred.

Fixing the companion `study_progress_tracker` core→feature issue (moving the
`StudentAttempt` model into core and introducing the lookup interface) naturally
resolves this one too, since `DashboardService` only needs the repository to feed
`StudyProgressTracker`.
