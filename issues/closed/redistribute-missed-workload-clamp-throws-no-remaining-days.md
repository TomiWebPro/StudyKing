# `redistributeMissedWorkload` throws (via `clamp(1, 0)`) when the plan has no remaining non-rest days

**Severity:** minor
**Affected area:** Planner — `lib/features/planner/services/personal_learning_plan_service.dart` (`redistributeMissedWorkload`); callers: `recordDailyAdherence`, `PlannerService.redistributeMissedWorkload` → mentor `modify_plan` tool
**Reported by:** codebase audit

## Description

`redistributeMissedWorkload` computes the number of future non-rest days and then, when the student has been away at least one day, clamps the redistribution window:

```dart
final remainingDays = plan.dailyPlans.where((d) =>
  d.date.dateOnly.isAfter(todayStart) && !d.isRestDay
).length;
final daysSinceLastActivity = StudentIdService().getDaysSinceLastActivity();
if (daysSinceLastActivity > 0) {
  redistributeDays = daysSinceLastActivity.clamp(1, remainingDays);   // line 735
}
```

Dart's `num.clamp(lower, upper)` throws `ArgumentError` when `lower > upper`. This was verified empirically with the project SDK (`dart` 3.x): `5.clamp(1, 0)` throws `Invalid argument(s): 1`. So whenever `remainingDays == 0` (the plan's last day is today or earlier, or every remaining future day is a rest day) **and** the student has been away ≥ 1 day, the method throws.

The throw is caught by the method's own catch (lines 765-768), which logs a warning and returns `Result.failure` — so the missed workload is **never redistributed** in exactly the scenario where the student just returned after a lapse. Through `PlannerService.redistributeMissedWorkload` (`planner_service.dart:829-838` → `redistributeMissedWorkloadForStudent:694`) the failure also surfaces to the mentor agent's `modify_plan` tool as a generic localized error (`modify_plan_tool.dart:184-193`).

## Steps to reproduce

1. Have a plan whose day range ends today (or whose remaining future days are all rest days), so `remainingDays == 0`.
2. Make `StudentIdService().getDaysSinceLastActivity()` return ≥ 1 (student was away at least one day).
3. Trigger redistribution — either:
   - call `recordDailyAdherence` with an adherence score < 0.3 and `plannedMinutes > 0` (today is a planned day), which calls `redistributeMissedWorkload` at line 622; or
   - call `PlannerService.redistributeMissedWorkload(missedMinutes)` (the `modify_plan` tool's `redistribute` action).

**Expected vs Actual**

- **Expected:** when there are no future non-rest days there is nothing to redistribute onto, so the method should no-op gracefully (`Result.success(null)`); otherwise redistribute across `daysSinceLastActivity` days (capped at `remainingDays`).
- **Actual:** `ArgumentError` is thrown at line 735, caught, and returned as `Result.failure('PersonalLearningPlanService.redistributeMissedWorkload: Invalid argument(s): 1')`. The plan is not saved, `lastRedistributionDate` metadata is not set, and the mentor tool reports an error.

## Code analysis

- `lib/features/planner/services/personal_learning_plan_service.dart:730-736` — `remainingDays` can legitimately be `0`; `daysSinceLastActivity.clamp(1, remainingDays)` then throws.
- `lib/features/planner/services/personal_learning_plan_service.dart:765-768` — catch converts the throw into `Result.failure`, masking it as a normal failure.
- `lib/features/planner/services/personal_learning_plan_service.dart:619-627` — `recordDailyAdherence` calls this whenever adherence < 0.3 on a planned day; a student returning on the plan's final day hits the throw.
- `lib/features/planner/services/planner_service.dart:829-838` and `personal_learning_plan_service.dart:684-699` — `redistributeMissedWorkloadForStudent` path used by the mentor `modify_plan` tool (`lib/features/mentor/services/tools/modify_plan_tool.dart:184`).
- Distinct from `issues/open/redistribute-missed-workload-first-day-cap.md`, which reports the per-day extra-minutes cap; that issue does not cover the `clamp` throw.

## Suggested approach

Guard the zero-remaining-days case before the clamp, e.g.:

```dart
if (daysSinceLastActivity > 0) {
  redistributeDays = remainingDays == 0
      ? 0
      : daysSinceLastActivity.clamp(1, remainingDays);
}
if (redistributeDays == 0) return Result.success(null); // nothing to redistribute onto
```

(Or simply early-return `Result.success(null)` when `remainingDays == 0`.) Add a unit test: plan with all future days as rest days (or plan ending today), `daysSinceLastActivity >= 1`, assert `isSuccess` and that no `ArgumentError` is raised.
