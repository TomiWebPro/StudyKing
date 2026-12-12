# PlanAdherenceOrchestrator.recordActivity discards recordDailyAdherence's Result — failed adherence write masked as success
Status: claimed by opencode-agent at 2026-10-11T23:54:11Z

## Severity
Medium — every focus/practice/tutor session reports adherence as recorded even when the Hive write failed, so adherence stats, the mentor's adherence deviation checks, and "low adherence" nudges silently miss the session. Same defect class as the recently fixed `StudyTimerService` (61e541b) and `PracticeSessionService.autoSaveSession`.

## Affected area
Core services / Planner — `lib/core/services/plan_adherence_orchestrator.dart` (`recordActivity`); callee `lib/features/planner/services/personal_learning_plan_service.dart:579` (`recordDailyAdherence`); live callers `lib/features/focus_mode/presentation/focus_timer_screen.dart:238` (`_recordAdherence`), `lib/features/teaching/services/tutor_service.dart:298`, `lib/features/practice/presentation/screens/practice_session_screen.dart:545`.

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. `recordActivity` (lines 264-282) has the right signature (`Future<Result<void>>`) but awaits `_planService.recordDailyAdherence(...)` at line 271 **discarding the `Future<Result<void>>`**, then returns `Result.success(null)` unconditionally at line 277:

```dart
await _planService.recordDailyAdherence(   // line 271 — Result discarded
  studentId: studentId,
  actualQuestions: actualQuestions,
  actualMinutes: actualMinutes,
  planId: planId,
);
return Result.success(null);               // line 277 — unconditional
```

`recordDailyAdherence` catches every exception internally (`personal_learning_plan_service.dart:585` try / `:644-647` catch → `Result.failure`) and **never throws**; the underlying `PlanAdherenceRepository.create` → `Repository.put` (`lib/core/data/repository.dart:67-75`) also catches internally and returns `Result.failure`. Therefore the `catch` at `plan_adherence_orchestrator.dart:278-281` is unreachable for the realistic failure modes (box not open / disk full / corrupted box), and any adherence-write failure is silently converted into `Result.success(null)`.

The three production callers also discard `recordActivity`'s result (`focus_timer_screen.dart:238`, `tutor_service.dart:298`, `practice_session_screen.dart:545`), so even the masked success is not surfaced — but the root cause is `recordActivity` swallowing the inner `Result`.

## Steps to reproduce
1. Make the `plan_adherence` Hive box unavailable/failing (box not open, disk full).
2. Complete a focus session (→ `_recordAdherence` → `recordActivity` at `focus_timer_screen.dart:238`), a practice session (`practice_session_screen.dart:545`), or a tutor session (`tutor_service.dart:298`).
3. Observe: the session completes normally, but no adherence row is written; `checkAdherence`/`getDailyAdherenceFeedback` and the mentor's low-adherence nudges never see the activity.

**Expected vs Actual**

- **Expected:** the `recordDailyAdherence` `Result` is checked; on failure `recordActivity` logs with `_logger.w` and returns `Result.failure(...)` so callers can react.
- **Actual:** the `Result` is discarded and `recordActivity` returns `Result.success(null)` regardless of whether the adherence row was persisted.

## Code analysis
- `lib/core/services/plan_adherence_orchestrator.dart:271` — `await _planService.recordDailyAdherence(...)` result discarded.
- `lib/core/services/plan_adherence_orchestrator.dart:277` — unconditional `return Result.success(null);`.
- `lib/core/services/plan_adherence_orchestrator.dart:278-281` — `catch` only fires for thrown exceptions, which `recordDailyAdherence` never throws for Hive errors.
- `lib/features/planner/services/personal_learning_plan_service.dart:579` — `Future<Result<void>> recordDailyAdherence(...)`.
- `lib/features/planner/services/personal_learning_plan_service.dart:644-647` — internal `catch` returns `Result.failure(e.toString())` (never rethrows).
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` instead of throwing.
- Callers that also discard the (already-masked) result: `focus_timer_screen.dart:238`, `tutor_service.dart:298`, `practice_session_screen.dart:545`.
- Distinct from closed `record-daily-adherence-planid-uses-studentid.md`, which fixed the `planId` value (commit 5be428c), not the discarded `Result`.

## Suggested approach
```dart
final result = await _planService.recordDailyAdherence(
  studentId: studentId,
  actualQuestions: actualQuestions,
  actualMinutes: actualMinutes,
  planId: planId,
);
if (result.isFailure) {
  _logger.w('Failed to record plan adherence for $studentId', result.error);
  return Result.failure(result.error);
}
return Result.success(null);
```
Optionally, the three callers should also branch on `recordActivity`'s `Result` instead of discarding it. Add a hand-written-fake test where `recordDailyAdherence` returns `Result.failure`, asserting `recordActivity` propagates `Result.failure` instead of `Result.success`.
