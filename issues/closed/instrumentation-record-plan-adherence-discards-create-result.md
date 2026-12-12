# `InstrumentationService.recordPlanAdherence` discards `PlanAdherenceRepository.create()`'s `Result` — failed adherence writes masked as success
Status: claimed by opencode-agent at 2026-10-11T22:46:35Z

## Severity
Medium — a failed adherence-metric write is silently dropped while the method returns `Result.success`, so the session-tracker UI reports "adherence recorded" and downstream adherence nudges/reports compute from incomplete data.

## Affected area
Core services / instrumentation — `lib/core/services/instrumentation_service.dart` (`recordPlanAdherence`); caller `lib/features/sessions/presentation/session_tracker_screen.dart:234-238`.

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* The closed `instrumentationservice-result-t-violations.md` issue fixed the *raw return type* (the method previously returned `void` with no try-catch); the current code wraps the body in `try`/`catch` and returns `Future<Result<void>>` — **but it still discards the `Result` returned by `_adherenceRepository?.create(model)`** (line 125):

```dart
await _adherenceRepository?.create(model);   // line 125 — Future<Result<void>> dropped
return Result.success(null);                 // line 126 — unconditional
```

`PlanAdherenceRepository.create` (`lib/core/data/repositories/plan_adherence_repository.dart:17-21`) returns `Future<Result<void>>` via `Result.capture(() => super.save(...))`, and `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure` — it never throws. So when the `planAdherence` box is unwritable, `create` returns `Result.failure`, the `await` completes normally, and `recordPlanAdherence` returns `Result.success(null)`. The adherence record is lost, but the caller (`session_tracker_screen.dart:238`) checks `recordResult.isSuccess` and shows the success path — the user is told adherence was recorded when it was not, and `getAverageAdherence`/`getConsecutiveLowAdherenceDays` (which drive plan-adjustment nudges) under-count.

This is the write-method counterpart that the closed issue did not cover: its suggested approach (issue line 75) was itself `await _adherenceRepository.create(model); return Result.success(null);` — which reproduces the same discard.

## Steps to reproduce
1. Make the `planAdherence` Hive box unwritable (box not open / disk full) so `Repository.put` returns `Result.failure`.
2. Complete a practice session so `session_tracker_screen.dart:238` calls `instrumentation.recordPlanAdherence(...)`.
3. Observe: `recordPlanAdherence` returns `Result.success`, the tracker shows the recorded state, but `PlanAdherenceRepository.getByStudent` has no new record and no warning is logged for the dropped write.

**Expected vs Actual**

- **Expected:** the `create` `Result` is checked; on `isFailure` the method logs with `_logger.w` and returns `Result.failure(createResult.error)`.
- **Actual:** write failures are silently dropped and `Result.success` is returned.

## Code analysis
- `lib/core/services/instrumentation_service.dart:125` — `await _adherenceRepository?.create(model);` result discarded.
- `lib/core/services/instrumentation_service.dart:126` — unconditional `return Result.success(null);`.
- `lib/core/data/repositories/plan_adherence_repository.dart:17-21` — `create` returns `Future<Result<void>>` and never throws.
- `lib/core/data/repository.dart:67-75` — `put` catches internally, returns `Result.failure`.
- `lib/features/sessions/presentation/session_tracker_screen.dart:234-238` — caller inspects `recordResult`, which can never be a failure due to this discard.
- `issues/closed/instrumentationservice-result-t-violations.md` — fixed the raw return type only; the write-`Result` discard remained.

## Suggested approach
```dart
final createResult = await _adherenceRepository?.create(model);
if (createResult != null && createResult.isFailure) {
  _logger.w('Failed to persist plan adherence for $studentId', createResult.error);
  return Result.failure(createResult.error!);
}
return Result.success(null);
```
Add a unit test with a fake `PlanAdherenceRepository` whose `create` returns `Result.failure`, asserting `recordPlanAdherence` propagates the failure instead of returning success.
