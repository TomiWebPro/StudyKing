# `create_plan` tool returns `plan.studentId` as `planId` in its result
Status: claimed by opencode-agent at 2026-10-11T13:25:52Z

## Severity
Minor — the mentor agent receives the student UUID labeled as the plan id

## Affected area
Mentor agent tools — `lib/features/mentor/services/tools/create_plan_tool.dart:49`

## Description
`CreatePlanTool.execute` reports the plan's id back to the LLM agent, but reads the wrong field:

```dart
return {
  'success': plan != null,
  'planId': plan?.studentId ?? '',   // line 49
  ...
};
```

`PersonalLearningPlan` has two distinct fields — `studentId` and `planId` (`lib/features/planner/data/models/personal_learning_plan_model.dart`). `PlannerService.generatePlan` persists every generated plan through `_persistGeneratedPlan`, which assigns a fresh UUID:

```dart
final planId = const Uuid().v4();
final namedPlan = plan.copyWith(planId: planId, ...);
await planRepo.savePlan(namedPlan);
```
(`lib/features/planner/services/planner_service.dart:190-204`, called from `generatePlan` at line 259.)

So for any generated plan, `plan.studentId` (the student's UUID) ≠ `plan.planId` (the plan's UUID), and the tool hands the agent the student UUID labeled `planId`.

This is the same defect class as the open `modify-plan-tool-returns-studentid-as-planid.md` issue, which covers the three `modify_plan_tool.dart` return sites (lines 121, 161, 232) — but that issue explicitly scopes itself to `modify_plan_tool.dart` and does not list `create_plan_tool.dart`. The `create_plan` path was missed.

## Steps to reproduce
1. Ask the mentor agent to create a plan (`create_plan` with `course` + `daysValue`).
2. Inspect the tool result JSON returned to the agent loop.

**Expected vs Actual**

- **Expected:** `'planId'` equals the plan's own id (`plan.planId`, the UUID assigned by `_persistGeneratedPlan`).
- **Actual:** `'planId'` equals `plan.studentId` — the student's UUID. Any agent logic that echoes the id back as a plan id fails: `PlannerService.setActivePlanId`/`deletePlan` validate `plans.any((p) => p.planId == planId)` (`planner_service.dart:155, 173`) and reject the student UUID with "Plan <student-uuid> does not belong to student".

## Code analysis
- `lib/features/mentor/services/tools/create_plan_tool.dart:49` — `'planId': plan?.studentId ?? ''`.
- `lib/features/planner/services/planner_service.dart:259` — `generatePlan` returns `_persistGeneratedPlan(...)`.
- `lib/features/planner/services/planner_service.dart:190-204` — `_persistGeneratedPlan` sets `planId = const Uuid().v4()`, distinct from `studentId`.
- `lib/features/planner/data/models/personal_learning_plan_model.dart` — distinct `studentId` and `planId` fields (`planId` defaults to `studentId` only when no id was assigned; persisted plans always get a real UUID).
- Open issue `issues/open/modify-plan-tool-returns-studentid-as-planid.md` — same defect class, but its file list is `modify_plan_tool.dart` only.

## Suggested approach
Change line 49 to `'planId': plan?.planId ?? ''`. Add a unit test with a fake `PlannerService` whose `generatePlan` returns a plan with `planId` ≠ `studentId`, asserting the tool result's `planId` equals `plan.planId`.
