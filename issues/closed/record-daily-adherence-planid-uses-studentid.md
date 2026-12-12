# `recordDailyAdherence` writes `plan.studentId` into the adherence record's `planId` field

**Severity:** minor
**Affected area:** Planner — `lib/features/planner/services/personal_learning_plan_service.dart` (`recordDailyAdherence`)
**Reported by:** codebase audit

## Description

`recordDailyAdherence` builds the `PlanAdherenceModel` with:

```dart
planId: planId ?? plan.studentId,   // line 606
```

When the optional `planId` parameter is omitted, the record's `planId` column is filled with the **studentId** instead of the plan's own id (`plan.planId`). `PersonalLearningPlan` has a dedicated `planId` field (model line 33; defaults to `studentId` but is explicitly set to a distinct stored id by `PlannerService.generatePlanFromSyllabus` when regenerating over an existing plan — `planner_service.dart:284-287` does `result.data!.copyWith(planId: existingPlanId)` and re-saves).

All three production callers omit `planId` (`focus_timer_screen.dart:238`, `practice_session_screen.dart:532`, `tutor_service.dart:298` — via `PlanAdherenceOrchestrator.recordActivity`, `plan_adherence_orchestrator.dart:263-267`), so after a syllabus-plan regeneration the adherence rows are permanently linked to the studentId while the active plan's real id is `existingPlanId`. The wrong value is persisted (`plan_adherence_model_adapter.dart:48` writes `obj.planId`) and exported.

## Steps to reproduce

1. Generate a plan from a syllabus, then regenerate it over the same plan (the flow that passes `existingPlanId` to `generatePlanFromSyllabus`).
2. Complete a practice/focus/tutor session so adherence is recorded.
3. Inspect the `PlanAdherenceModel` row: `planId` equals the student id, not the plan's `existingPlanId`.

**Expected vs Actual**

- **Expected:** `planId: planId ?? plan.planId` — the adherence record references the plan it belongs to.
- **Actual:** `planId: planId ?? plan.studentId` — references the student (wrong field; only coincidentally equal for plans that never had an explicit `planId`).

## Code analysis

- `lib/features/planner/services/personal_learning_plan_service.dart:606` — `planId: planId ?? plan.studentId,` inside the `PlanAdherenceModel(...)` construction (lines 595-607).
- `lib/features/planner/services/personal_learning_plan_service.dart:568-573` — `recordDailyAdherence({required String studentId, required int actualQuestions, required int actualMinutes, String? planId})`.
- `lib/features/planner/data/models/personal_learning_plan_model.dart:33,50` — `planId` field, `planId = planId ?? studentId` default.
- `lib/features/planner/services/planner_service.dart:284-287` — regeneration flow sets an explicit `planId` distinct from `studentId`.

## Suggested approach

Change line 606 to `planId: planId ?? plan.planId,`. Optionally thread the real `planId` through `PlanAdherenceOrchestrator.recordActivity` so the parameter is actually populated (it is currently always `null` in production).
