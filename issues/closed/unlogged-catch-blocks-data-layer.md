# Unlogged catch blocks in data layer (repositories/services) — `Result.failure` without logging

**Severity:** minor
**Affected area:** Core data layer — `Repository.openBox`, topic/flashcard repositories, `InstrumentationService`, `DatabaseMigration`, `PersonalLearningPlanService`
**Reported by:** codebase audit

## Description

AGENTS.md error-handling conventions state: "Empty `catch (_) {}` blocks are forbidden. **Every catch must log the error with a descriptive message**." The following catch blocks capture the exception into a `Result.failure(e.toString())` (or a fallback) but never log it, discarding the stack trace and context. Production failures in box initialization, dashboard generation, and export become undiagnosable: callers see only a string, and logs show nothing.

The previously closed `catch-blocks-missing-logger.md` covered `lesson_recap_service`, `subject_repository`, `tutor_session_repository`, and `data_backup_service`. The locations below are disjoint from that set and remain unfixed.

## Steps to reproduce

Not applicable — visible via source inspection. Behavioral impact: force any underlying Hive/storage error (e.g., open a box that was already opened with a different type, or corrupt the version box) and observe that no log record is emitted even though the operation fails.

## Expected vs Actual

- **Expected:** every `catch` logs the error with a descriptive message (`_logger.w('...', e)` for expected paths, `_logger.e(...)` for unexpected ones) before returning `Result.failure(...)`.
- **Actual:** the exception is stringified into the failure result (or dropped) and never logged.

## Code analysis

- `lib/core/data/repository.dart:42-54` — `openBox()` recovery catches `on HiveError` / `on TypeError`, closes and reopens the box, but neither catch logs. The class already has `static final Logger _logger` (line 10) used in `put`/`get`/`getAll`/`delete`. If the reopen also fails, the error escapes with zero log context; if it succeeds, the original type-mismatch failure is invisible.
- `lib/core/data/repositories/topic_repository.dart:11-14` — `init()` catch returns `Result.failure(e.toString())` with no logging; the class declares no `Logger` at all.
- `lib/features/flashcards/data/repositories/flashcard_repository.dart:11-14` — same pattern in `init()`; no `Logger` declared.
- `lib/features/flashcards/data/repositories/concept_map_repository.dart:11-14` — same pattern in `init()`; no `Logger` declared.
- `lib/features/flashcards/data/repositories/study_guide_repository.dart:11-14` — same pattern in `init()`; no `Logger` declared.
- `lib/core/services/instrumentation_service.dart:202-204` — `getInstrumentationDashboard` catch returns `Result.failure(e.toString())` without logging, although the class has `static final Logger _logger` (line 81) and uses it in sibling methods (e.g., `getAdherenceHistory` at line 213).
- `lib/core/services/instrumentation_service.dart:253-255` — `exportInstrumentationData` catch returns `Result.failure(e.toString())` without logging (same `_logger` available).
- `lib/core/data/database_migration.dart:46-50` — outer `catch (e)` of `validate()` returns `DatabaseValidationResult(isValid: false, error: e.toString())` without logging; `_logger` exists (line 6) and the inner per-box catch at lines 35-38 does log — the outer one does not.
- `lib/features/planner/services/personal_learning_plan_service.dart:106-109` — `_buildPlan`'s `catch` around `_repository.init()` returns `Result.failure(e.toString())` with no log, while the sibling adherence-init catch at lines 112-115 logs via `_logger.w('Failed to initialize adherence repository', e)`. Inconsistent handling of identical operations.

## Suggested approach

1. In each listed catch, add a `_logger.w('<descriptive message>', e)` (or `.e()` for genuinely unexpected exceptions) before returning the failure.
2. For the four repositories with no `Logger` (topic, flashcard, concept-map, study-guide), add `static final Logger _logger = const Logger('<ClassName>');` at class level per the Logger convention.
3. `repository.dart:openBox` should log which error triggered the close-and-reopen recovery (HiveError vs TypeError), including `boxName`.
4. Verify with `flutter analyze` (must stay clean) and the existing repository/service tests.
