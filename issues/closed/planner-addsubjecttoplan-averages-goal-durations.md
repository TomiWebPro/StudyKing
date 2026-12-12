# `PlannerService.addSubjectToPlan` averages goal durations, shortening the plan below its longest goal

Status: claimed by opencode-agent at 2026-10-14T01:02:16Z
## Severity
High — the regenerated plan is shorter than the longest syllabus goal, so
that goal's topics are silently dropped from every daily plan; the student
can never complete the syllabus inside the plan.

## Affected area
`lib/features/planner/services/planner_service.dart:325`

## Description
`addSubjectToPlan` combines the existing plan's goals with the new goal and
derives the regenerated plan's duration as the **arithmetic mean** of the
goals' `targetDays`:

```dart
final combinedGoals = [...existingGoals, newGoal];
final overallDays = combinedGoals.fold<int>(0, (sum, g) => sum + g.targetDays) ~/ combinedGoals.length;
final overallHours = combinedGoals.fold<int>(0, (sum, g) => sum + g.targetHoursPerDay);
```

The very next line (`overallHours`) correctly **sums** the per-day hours,
which means the goals are studied **concurrently** (each day the student
does goal1.hours + goal2.hours + …). For concurrent goals the plan length
must be the **longest** goal (`max(targetDays)`), not the average. The
average is always ≤ the longest goal, so the plan is regenerated with
`PlanGenerationConfig(planDurationDays: overallDays.clamp(1, 365))`
(`:328-332`) that is too short.

`PersonalLearningPlanService._generateDailyPlans` then loops
`for (var day = 1; day <= config.planDurationDays; day++)`
(`personal_learning_plan_service.dart:881`) and walks `sortedRecs` with a
single `recommendationIndex` (`:858`, `:906`). Once the day budget is
exhausted, every remaining recommendation is never scheduled — even though
the plan summary still counts them in `totalSyllabusTopics`
(`personal_learning_plan_service.dart:280-282`).

## Steps to reproduce
1. Generate a plan with `SyllabusGoal(subjectId: math, targetDays: 30,
   targetHoursPerDay: 2)`.
2. Call `addSubjectToPlan(newGoal: SyllabusGoal(subjectId: physics,
   targetDays: 7, targetHoursPerDay: 1), existingPlan: plan)`.
3. Inspect the returned plan's `planDurationDays` and its `dailyPlans`.

**Expected vs Actual**

- **Expected:** `planDurationDays == 30` (the longest goal; both subjects
  run concurrently at 3 h/day). All math + physics topics are scheduled.
- **Actual:** `planDurationDays == (30 + 7) ~/ 2 == 18`. Physics topics
  that would fall on days 19–30 are dropped from every `dailyPlans`
  entry; the plan can never schedule (or complete) them.

## Code analysis
- `lib/features/planner/services/planner_service.dart:325` — averages
  `targetDays`; should take the max for concurrent goals.
- `lib/features/planner/services/planner_service.dart:326` — correctly
  sums `targetHoursPerDay`, proving the concurrent-study model.
- `lib/features/planner/services/planner_service.dart:328-332` — the
  wrong `overallDays` feeds `PlanGenerationConfig.planDurationDays`.
- `lib/features/planner/services/personal_learning_plan_service.dart:881`
  — day loop is bounded by the (too-short) `planDurationDays`.
- `lib/features/planner/services/personal_learning_plan_service.dart:906`
  — `recommendationIndex` never advances past the exhausted budget, so
  leftover topics are dropped.

## Suggested approach
Replace the average with a max:

```dart
final overallDays = combinedGoals.fold<int>(
    0, (maxDays, g) => g.targetDays > maxDays ? g.targetDays : maxDays);
```

`combinedGoals` always contains at least `newGoal`, so the fold never
returns the initial `0`. Add a unit test in
`test/features/planner/services/planner_service_generation_test.dart`
asserting the regenerated plan's `planDurationDays` equals the longest
goal's `targetDays` (e.g. existing 3-day plan + new 7-day goal → 7).
