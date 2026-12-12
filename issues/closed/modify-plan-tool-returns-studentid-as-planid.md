# `modify_plan` tool returns `plan.studentId` as `planId` in its result
Status: claimed by agent-issue-fixer at 2026-10-11T15:36:55Z

**Severity:** minor
**Affected area:** Mentor agent tools — `lib/features/mentor/services/tools/modify_plan_tool.dart`
**Reported by:** codebase audit

## Description

Three of the four `modify_plan` actions report the plan's ID back to the LLM agent, but they read the wrong field — `studentId` instead of `planId`:

- `_adjustPace` (line 121): `'planId': plan?.studentId ?? ''`
- `_extendPlan` (line 161): `'planId': plan.studentId`
- `_changeTargets` (line 232): `'planId': plan?.studentId ?? ''`

`PersonalLearningPlan` has **two distinct fields**: `studentId` (model line 6) and `planId` (model line 33, defaulting to `studentId` only when none was assigned). `PlannerService._persistGeneratedPlan` assigns every persisted plan a real UUID: `final planId = const Uuid().v4(); ... plan.copyWith(planId: planId, ...)` (`planner_service.dart:197-201`), and `loadExistingPlan` returns that persisted plan. So for any generated plan, `plan.studentId` (the student's UUID) ≠ `plan.planId` (the plan's UUID), and the tool hands the agent the student UUID labeled as `planId`.

This is the same defect class as the now-closed `record-daily-adherence-planid-uses-studentid.md` (fixed for `personal_learning_plan_service.dart` by commit 5be428c); the mentor tool was missed.

## Steps to reproduce

1. Generate a plan (any `create_plan` action) — the persisted plan gets `planId = Uuid().v4()`.
2. Ask the mentor agent to modify the plan (e.g. `modify_plan` with `action: extend`, `extendDays: 2`).
3. Inspect the tool result JSON.

**Expected vs Actual**

- **Expected:** `'planId'` equals the plan's own id (`plan.planId`, the UUID set by `_persistGeneratedPlan`).
- **Actual:** `'planId'` equals `plan.studentId` — the student's UUID. Any agent logic that uses the returned id as a plan id fails: `PlannerService.setActivePlanId` and `deletePlan` validate `plans.any((p) => p.planId == planId)` (`planner_service.dart:155, 173`) and reject the student UUID with "Plan <student-uuid> does not belong to student".

## Code analysis

- `lib/features/mentor/services/tools/modify_plan_tool.dart:121` — `'planId': plan?.studentId ?? ''` (after `adjustPace` + `loadExistingPlan`).
- `lib/features/mentor/services/tools/modify_plan_tool.dart:161` — `'planId': plan.studentId` (after `extendPlan`).
- `lib/features/mentor/services/tools/modify_plan_tool.dart:232` — `'planId': plan?.studentId ?? ''` (after `changeTargets`).
- `lib/features/planner/services/planner_service.dart:197-201` — `_persistGeneratedPlan` sets a distinct `Uuid().v4()` planId on every persisted plan.
- `lib/features/planner/data/models/personal_learning_plan_model.dart:6,33,50` — distinct `studentId` and `planId` fields (`planId = planId ?? studentId` default).
- The tool's own parameter schema advertises `planId` as "Plan ID (omit to use the current active plan)" (`modify_plan_tool.dart:32-35`), so the output field is meant to carry the plan identifier.

## Suggested approach

Change the three returns to read the plan's own id:

- line 121 → `'planId': plan?.planId ?? ''`
- line 161 → `'planId': plan.planId`
- line 232 → `'planId': plan?.planId ?? ''`

Add a unit test with a fake `PlannerService` whose `loadExistingPlan` returns a plan with `planId` ≠ `studentId`, asserting each action's result `planId` equals `plan.planId`.
