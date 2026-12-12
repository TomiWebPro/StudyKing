# `study_progress_tracker.dart` (core) imports from practice & questions features — core→feature architecture violation (failing test)
Status: claimed by ling-issue-fixer at 2026-10-12T05:46:00Z

**Severity:** minor
**Affected area:** Core services / architecture — `lib/core/services/study_progress_tracker.dart`
**Reported by:** `flutter test test/architecture/architectural_constraints_test.dart`

## Description

The architecture contract enforces "no core imports from feature modules"
(`test/architecture/architectural_constraints_test.dart`, group *Core → Feature imports*)
with an explicit allowlist of core files that may reference feature types for wiring.
`StudyProgressTracker` — a **core** service — is **not** on that allowlist, yet it
imports two feature modules:

```dart
import 'package:studyking/features/practice/data/models/student_attempt_model.dart';        // line 8
import 'package:studyking/features/questions/data/repositories/question_repository.dart';    // line 16
```

Two distinct problems:

1. **`StudentAttempt` is defined in a feature but returned by a core repository.**
   `AttemptRepository` (core, `lib/core/data/repositories/attempt_repository.dart`)
   returns `List<StudentAttempt>`, and `StudyProgressTracker.getOverallStats` consumes
   it (`attemptsResult.data ?? []`, line 49). A core repository exposing a
   feature-defined model is the root inconsistency — the model belongs in core.
2. **`QuestionRepository` (questions feature) is a direct dependency.** It is used in
   `_countDistinctTopicsStudied` (lines 119-137) to join attempts to their questions and
   resolve real `topicId`s (replacing the old question-id-prefix heuristic).

## Steps to reproduce

1. Run `flutter test test/architecture/architectural_constraints_test.dart`.
2. Observe the *Core → Feature imports* test fails:

```
Core-to-feature import violations (1):
  lib/core/services/study_progress_tracker.dart (2 import(s))
```

## Expected vs Actual

- **Expected:** core modules depend only on other core modules (or on allowlisted wiring
  files); the architecture test passes.
- **Actual:** the test is red; `study_progress_tracker.dart` is reported as the only
  core file with feature imports.

## Code analysis

- `lib/core/services/study_progress_tracker.dart:8` — imports
  `features/practice/data/models/student_attempt_model.dart` (`StudentAttempt`).
- `lib/core/services/study_progress_tracker.dart:16` — imports
  `features/questions/data/repositories/question_repository.dart` (`QuestionRepository`).
- `lib/core/services/study_progress_tracker.dart:23` — `final QuestionRepository? _questionRepo;`
- `lib/core/services/study_progress_tracker.dart:44-49` — `_attemptRepo.getByStudent(studentId)`
  returns `List<StudentAttempt>` (feature model) into core.
- `lib/core/services/study_progress_tracker.dart:119-137` — `_countDistinctTopicsStudied`
  calls `_questionRepo.get(questionId)` to resolve `topicId`.
- `lib/core/data/repositories/attempt_repository.dart` — core repository whose public
  API returns the feature-defined `StudentAttempt`.
- `test/architecture/architectural_constraints_test.dart:134-202` — the core→feature
  rule and its allowlist (`study_progress_tracker.dart` is absent).
- Companion violation (downstream consumer): `lib/features/dashboard/services/dashboard_service.dart:13`
  — see `dashboard-service-cross-feature-import.md`.

## Suggested approach

1. **Move `StudentAttempt` into core.** Relocate
   `lib/features/practice/data/models/student_attempt_model.dart` to
   `lib/core/data/models/student_attempt_model.dart` (and update the Hive type registration
   / imports). It is already part of the core `AttemptRepository`'s public API, so it is a
   core model by ownership. Update `attempt_repository.dart`, `mastery_recorder.dart`,
   `mistake_review_service.dart`, `study_progress_tracker.dart` and their tests to the new
   path.
2. **Introduce a core question-lookup interface.** Define e.g.
   `abstract class QuestionLookup { Future<Result<Question?>> get(String id); }` in
   `lib/core/data/repositories/`, have `QuestionRepository` implement it, and change
   `StudyProgressTracker`'s `_questionRepo` field/param to the interface type. Core then
   depends only on the interface; the questions feature keeps the concrete repository.
3. After both, `study_progress_tracker.dart` has zero `package:studyking/features/`
   imports and can be removed from any allowlist consideration; the test goes green.

Resolving this also unblocks the companion `dashboard-service-cross-feature-import.md`
issue, because `DashboardService` only imports `QuestionRepository` to forward it into
`StudyProgressTracker`.
