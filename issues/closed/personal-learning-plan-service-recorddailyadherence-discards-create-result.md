# `PersonalLearningPlanService.recordDailyAdherence` discards `PlanAdherenceRepository.create()`'s `Result` — failed adherence write masked as success
Status: claimed by opencode-agent:ling-3.1 at 2026-10-11T23:24:48Z

## Severity
Medium — a failed adherence-record write is silently dropped while the method returns `Result.success`, so adherence stats, the mentor's adherence-deviation checks, and low-adherence nudges silently miss the session. This is the innermost layer of the discard chain; the open `plan-adherence-orchestrator-recordactivity-discards-adherence-result.md` issue covers the orchestrator call site and the open `instrumentation-record-plan-adherence-discards-create-result.md` issue covers `InstrumentationService`, but neither covers this write site inside `recordDailyAdherence` itself — even if both callers are fixed, this method still cannot propagate the failure.

## Affected area
Planner — `lib/features/planner/services/personal_learning_plan_service.dart` (`recordDailyAdherence`, lines 579-647; discard at line 620; unconditional success at line 643).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. `recordDailyAdherence` has the right signature (`Future<Result<void>>`) but awaits `_adherenceRepository.create(model)` at line 620 **discarding the `Future<Result<void>>`**, then falls through to `return Result.success(null)` at line 643:

```dart
await _adherenceRepository.create(model);   // line 620 — Future<Result<void>> dropped
...
return Result.success(null);                // line 643 — unconditional
```

`PlanAdherenceRepository.create` → `Repository.put` (`lib/core/data/repository.dart:67-75`) catches every exception internally and returns `Result.failure` — it never throws. So when the `plan_adherence` box is unwritable (box not open, disk full, corrupted box), `create` returns `Result.failure`, the `await` completes normally, the `catch` at lines 644-647 is unreachable for the realistic failure modes, and the method reports success. The adherence row is lost while every caller (`PlanAdherenceOrchestrator.recordActivity`, and through it focus/practice/tutor session completion) is told the activity was recorded.

## Steps to reproduce
1. Make the `plan_adherence` Hive box unavailable/failing (box not open, disk full).
2. Complete any session that records adherence (focus session via `focus_timer_screen.dart:238`, practice session via `practice_session_screen.dart:545`, tutor session via `tutor_service.dart:298`).
3. Observe: the session completes normally and reports adherence recorded, but `PlanAdherenceRepository.getByStudent` has no new record; `checkAdherence`/`getDailyAdherenceFeedback` and the mentor's low-adherence nudges never see the activity.

**Expected vs Actual**

- **Expected:** the `create` `Result` is checked; on failure the error is logged (`_logger.w`) and `Result.failure(...)` is returned so callers can surface the write failure.
- **Actual:** write failures are silent; the method returns `Result.success(null)` and the adherence record is lost.

## Code analysis
- `lib/features/planner/services/personal_learning_plan_service.dart:620` — `await _adherenceRepository.create(model);` result discarded.
- `lib/features/planner/services/personal_learning_plan_service.dart:643` — `return Result.success(null);` unconditional.
- `lib/features/planner/services/personal_learning_plan_service.dart:579` — method signature `Future<Result<void>> recordDailyAdherence({...})`.
- `lib/core/data/repositories/plan_adherence_repository.dart:17-21` — `create` returns `Future<Result<void>>` via `Result.capture(() => super.save(...))`.
- `lib/core/data/repository.dart:67-75` — `put` catches internally and returns `Result.failure` instead of throwing.

## Suggested approach
```dart
final createResult = await _adherenceRepository.create(model);
if (createResult.isFailure) {
  _logger.w('Failed to record daily adherence', createResult.error);
  return Result.failure(createResult.error);
}
```
