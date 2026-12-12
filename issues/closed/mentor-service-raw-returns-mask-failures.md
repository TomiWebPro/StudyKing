# MentorService public methods return raw types and mask repository failures as empty/defaults
Status: claimed by builder-ling at 2026-10-12T05:23:56Z

## Severity
Minor — storage failures surface as "no data" instead of errors; violates the `Result<T>` convention

## Affected area
Mentor — `lib/features/mentor/services/mentor_service.dart` (`suggestNextAction`, `getRecentNudges`, `getUpcomingLessons`)

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* Three public `MentorService` methods return raw types and collapse repository `Result`s with `data ?? <empty>`, making storage failures indistinguishable from genuinely empty data:

- `suggestNextAction()` (line 439) → `Future<MentorAction>`:
  ```dart
  final recommendationsResult = await _progressTracker.getRecommendations(_studentId);
  final recommendations = recommendationsResult.data ?? [];
  ```
  A failed `getRecommendations` query is masked as "no recommendations", so the mentor silently falls through to the subjects/doing-well branch instead of surfacing the error. The caller (`mentor_screen.dart` `_loadSuggestedAction`) has no way to detect the failure.

- `getRecentNudges({int limit = 10})` (line 465) → `Future<List<EngagementNudgeModel>>`:
  ```dart
  final result = await _nudgeRepo.getRecentByStudent(_studentId, limit: limit);
  return result.data ?? [];
  ```
  A failed nudge-history read renders as an empty history.

- `getUpcomingLessons()` (line 470) → `Future<List<Session>>`:
  ```dart
  final result = await _contextBuilder.loadUpcomingLessons();
  return result.data ?? [];
  ```
  A failed upcoming-lessons read renders as "no upcoming lessons".

This is the same defect class as the open `remaining-services-raw-returns-mask-failures.md` issue, but that issue explicitly covers only `tutor_service.dart`, `practice_data_service.dart`, and `conversation_manager.dart` ("These files do not appear in any open or closed issue" — and its closed-scanner list does not include `mentor_service.dart`). `mentor_service.dart` was missed by both sweeps.

Note: the closed `mentor-misleading-accuracy-no-onboarding-guide.md` referenced `suggestNextAction()` at `mentor_service.dart:417-425` about its *selection logic* (picking the first recommendation), not its raw return type; the raw-return/failure-masking defect is distinct and unfixed.

## Steps to reproduce
1. Make the underlying repository fail (e.g. Hive box not open / corrupted) for `getRecommendations`, `getRecentByStudent`, or `loadUpcomingLessons`.
2. Open the Mentor screen and observe the suggested action / nudge history / upcoming lessons surfaces.

**Expected vs Actual**

- **Expected:** `Future<Result<MentorAction>>`, `Future<Result<List<EngagementNudgeModel>>>`, `Future<Result<List<Session>>>` with failures logged (`.w(...)`) and propagated as `Result.failure` so the UI can show an error/retry — matching `MentorContextBuilder`, `MentorScheduleHandler`, and the rest of the codebase.
- **Actual:** raw returns; repository failures silently become empty collections or a default `MentorAction`, with no error surfaced and no log of the failure.

## Code analysis
- `lib/features/mentor/services/mentor_service.dart:439-463` — `suggestNextAction`: `recommendationsResult.data ?? []` masks a failed recommendations query; `subjectsResult.data ?? []` masks a failed subject query.
- `lib/features/mentor/services/mentor_service.dart:465-468` — `getRecentNudges`: `result.data ?? []` masks a failed nudge read.
- `lib/features/mentor/services/mentor_service.dart:470-473` — `getUpcomingLessons`: `result.data ?? []` masks a failed upcoming-lessons read.
- `lib/features/mentor/presentation/mentor_screen.dart:235-252` — consumer `_loadSuggestedAction` treats any non-throwing return as success (`_suggestedAction = action`), so a masked failure shows a misleading default action.
- Open issue `issues/open/remaining-services-raw-returns-mask-failures.md` — same class, but its scope is `tutor_service.dart`, `practice_data_service.dart`, `conversation_manager.dart` only.

## Suggested approach
Convert the three methods to `Future<Result<T>>`: log repository failures with `_logger.w(...)` and return `Result.failure(...)` (returning `Result.success([])` only for genuinely empty *successful* queries). Update `mentor_screen._loadSuggestedAction` to branch on `isFailure` and set `_suggestedActionError = true` (it already has that state). Add unit tests with a fake `StudyProgressTracker`/`EngagementNudgeRepository`/`MentorContextBuilder` whose `getRecommendations`/`getRecentByStudent`/`loadUpcomingLessons` return `Result.failure`, asserting the methods propagate the failure instead of an empty/default value.
