# PlanAdherenceRepository discards inner write Results — adherence writes fail silently as success

Status: claimed by opencode-fixer at 2026-10-13T16:46:04Z
## Severity
High — `PlanAdherenceRepository.create` and `deleteByStudent` await `super.save`/`super.delete` inside `Result.capture` closures and discard the returned `Future<Result<void>>`. Since `Repository.save`/`delete` catch all exceptions internally and return `Result.failure` (they never throw), the closure always completes normally and both methods return `Result.success(null)` even when the Hive write failed. This silently drops every adherence record on write failure and makes the failure checks in the two service layers dead code.

## Affected area
Core data — `lib/core/data/repositories/plan_adherence_repository.dart` (`create` line 22-26, `deleteByStudent` line 87-94).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`"* and failures must propagate. Both service-level callers were already fixed to check the create result:

- `lib/core/services/instrumentation_service.dart:123-127` (`recordPlanAdherence`): `if (createResult != null && createResult.isFailure) { ... return Result.failure(...); }`
- `lib/features/planner/services/personal_learning_plan_service.dart:620-626` (`recordDailyAdherence`): same check.

But `create` is implemented as:

```dart
Future<Result<void>> create(PlanAdherenceModel model) async {
  return Result.capture(() async {
    await super.save(model.id, model);   // line 24 — Result discarded
  }, context: 'create');
}
```

`Result.capture` only converts *thrown* exceptions into failures. `super.save` → `Repository.put` (`lib/core/data/repository.dart:67-75`) catches internally and returns `Result.failure`, so the discarded failure never reaches `capture`, and `create` returns `Result.success(null)`. The service-level `isFailure` checks can never trigger. Same defect in `deleteByStudent` (line 99: `await super.delete(m.id);` discarded in a loop).

## Steps to reproduce
1. Make the `plan_adherence` Hive box unwritable (box not open, disk full) so `Repository.put` returns `Result.failure`.
2. Complete a focus, practice, or tutor session so `recordDailyAdherence` / `recordPlanAdherence` runs.
3. Observe: both services return `Result.success`, callers show the success path, but `getByStudent`/`getAverageAdherence` never see the record and no write failure is logged with the original error.

**Expected vs Actual**

- **Expected:** `create`/`deleteByStudent` return the `Result` of the underlying write; service-level `isFailure` checks fire; failure is logged with the original error message.
- **Actual:** write failures are indistinguishable from success; adherence data is silently lost.

## Code analysis
- `lib/core/data/repositories/plan_adherence_repository.dart:22-26` — `create` discards `super.save`'s `Result` inside `Result.capture`.
- `lib/core/data/repositories/plan_adherence_repository.dart:87-94` — `deleteByStudent` discards each `super.delete`'s `Result`.
- `lib/core/data/repository.dart:63-75, 97-105` — `save`/`put`/`delete` return `Result.failure` instead of throwing, so discarding the `Result` loses the only failure signal.
- `lib/core/services/instrumentation_service.dart:123-127` and `lib/features/planner/services/personal_learning_plan_service.dart:620-626` — dead checks that this bug defeats.

## Suggested approach
Follow the established pattern from `BadgeRepository.create` / `SourceRepository.create` (already fixed for the same defect class):

```dart
Future<Result<void>> create(PlanAdherenceModel model) async {
  final result = await super.save(model.id, model);
  if (result.isFailure) {
    _logger.w('Failed to persist plan adherence ${model.id}', result.error);
  }
  return result;
}
```

For `deleteByStudent`, propagate the first failed `super.delete` result (keeping a try/catch around `filterBy`, which does throw when the box is not open).
