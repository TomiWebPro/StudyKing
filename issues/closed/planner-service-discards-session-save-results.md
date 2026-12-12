# `PlannerService.scheduleLesson` / `dismissAllMissed` discard `SessionRepository.save()`'s `Result` — failed writes masked as success
Status: claimed by opencode-ling-agent at 2026-10-12T01:55:38Z

## Severity
Medium — failed session writes are silently dropped in `scheduleLesson` (lesson-readiness state never persists) and `dismissAllMissed` (sessions stay incomplete while the UI reports success). Inconsistent with the same file's `cancelLesson` (line 567) and `rescheduleLesson` (line 588), which correctly check `saveResult.isSuccess`.

## Affected area
Planner — `lib/features/planner/services/planner_service.dart` (`scheduleLesson` lines 515-554; discards at lines 543, 546, 551; `dismissAllMissed` lines 636-649; discard at line 644).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. Two methods await `sessionRepo.save(...)` discarding the `Future<Result<void>>`:

1. `scheduleLesson` (line 515) checks only the *first* save (line 529, `final result = await sessionRepo.save(...)`) but discards the three follow-up saves that mark lesson readiness (lines 543/546/551), then returns `Result.success(result.isSuccess)` (line 554). If a follow-up save fails, the session persists in Hive without `lessonIds`/`lessonReady: true` even though `LessonAgentService.generateLesson` succeeded — the lesson is generated but the session never shows as lesson-ready, with no error surfaced.
2. `dismissAllMissed` (line 636) loops over missed sessions discarding every `sessionRepo.save(dismissed.id, dismissed)` (line 644) and returns `Result.success(null)` (line 646) unconditionally. A failed write leaves the session incomplete in Hive while the "Dismiss All Missed" UI (`missed_lessons_section.dart:69` → `planner_providers.dart:246-248`) reports success.

`SessionRepository.save` → `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure` — it never throws — so the `catch` blocks (lines 555-558, 647-650) are unreachable for Hive-level failures.

## Steps to reproduce
1. Make the sessions Hive box unavailable/failing (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. Schedule a lesson via the mentor (`scheduleLesson`): observe the lesson agent generates the lesson and the call reports success, but the stored session still has `lessonReady: false` after reload.
3. Open the missed-lessons section and tap "Dismiss All Missed" (`dismissAllMissed`): observe success feedback, but the missed sessions are still incomplete after reload.

**Expected vs Actual**

- **Expected:** each save `Result` is checked; failures are logged (`_logger.w`) and surfaced (`Result.failure` / success flag `false`), leaving the session state untouched.
- **Actual:** save failures are silent; `scheduleLesson` reports success with stale readiness state and `dismissAllMissed` reports success while sessions remain incomplete.

## Code analysis
- `lib/features/planner/services/planner_service.dart:543` — `await sessionRepo.save(session.id, sessionWithLesson);` (lesson-ready state) result discarded.
- `lib/features/planner/services/planner_service.dart:546` — `await sessionRepo.save(session.id, failedSession);` result discarded.
- `lib/features/planner/services/planner_service.dart:551` — `await sessionRepo.save(session.id, failedSession);` (catch path) result discarded.
- `lib/features/planner/services/planner_service.dart:554` — `return Result.success(result.isSuccess);` only reflects the first save (line 529).
- `lib/features/planner/services/planner_service.dart:644` — `await sessionRepo.save(dismissed.id, dismissed);` result discarded inside the `dismissAllMissed` loop.
- `lib/features/planner/services/planner_service.dart:646` — `return Result.success(null);` unconditional.
- `lib/features/planner/services/planner_service.dart:567,588` — `cancelLesson`/`rescheduleLesson` show the correct in-file pattern (`final saveResult = ...; return Result.success(saveResult.isSuccess);`).
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.

## Suggested approach
Check each `save` `Result` (or factor a small helper) and propagate/log failures — e.g. in `dismissAllMissed` collect failures and return `Result.failure` (or a partial-success signal) when any save fails; in `scheduleLesson` log `_logger.w` and reflect the readiness-save outcome in the returned `Result`.
