# `extendPlan` crashes with "Bad state: No element" on a plan with empty `dailyPlans`
Status: claimed by opencode at 2026-10-11T14:04:57Z

**Severity:** minor
**Affected area:** Planner — `lib/features/planner/services/personal_learning_plan_service.dart` (`extendPlan`)
**Reported by:** codebase audit

## Description

`extendPlan` computes the extension anchor from the last daily plan without guarding for an empty list:

```dart
final plan = planResult.data;
if (plan == null) return Result.success(null);

final lastDay = plan.dailyPlans.last.date;   // <-- throws when dailyPlans is empty
```

`plan.dailyPlans` can legitimately be empty (e.g. a plan whose days were all removed/redistributed, or an imported/corrupted plan JSON with `"dailyPlans": []`). Calling `.last` on an empty list throws `Bad state: No element`, which propagates out of `extendPlan` — the method is declared to return `Future<Result<void>>` per the AGENTS.md `Result<T>` convention but instead crashes the caller.

## Steps to reproduce

1. Obtain a `PersonalLearningPlan` with `dailyPlans == []` (import a plan JSON with an empty dailyPlans array, or a plan whose days were all cleared).
2. Trigger plan extension (`extendPlan`, e.g. via the auto-extension check in `main.dart` or a plan-adjustment flow).

**Expected vs Actual**

- **Expected:** a graceful `Result.failure(...)` (or a no-op success) for a plan with no daily plans — no exception escapes the `Result<T>` contract.
- **Actual:** `Bad state: No element` thrown from `.last`, crashing the calling flow.

## Code analysis

- `lib/features/planner/services/personal_learning_plan_service.dart:764-770` — `extendPlan` loads the plan, null-checks `plan`, then calls `plan.dailyPlans.last.date` with no empty check.
- `lib/features/planner/services/personal_learning_plan_service.dart:771-786` — the extension loop builds new plans from `lastDay`, so an empty list has no valid anchor.
- Callers expect `Result`: `main.dart:594` awaits `plannerService.planService.extendPlan(...)` inside a try/catch that only logs — the crash is swallowed as a warning, silently disabling auto-extension.

## Suggested approach

Guard the empty case before `.last`: `if (plan.dailyPlans.isEmpty) { /* anchor to plan.generatedAt or return Result.failure('no daily plans') */ }`. Keep the throw-free `Result<T>` contract and add a unit test with an empty-`dailyPlans` plan asserting a failure/success result instead of an exception.
