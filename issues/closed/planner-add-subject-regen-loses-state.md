# Adding subjects monthly regenerates the plan from scratch — adherence, rest-days, redistribution lost
Status: claimed by sk-solidifier at 2026-10-19T22:16:30Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §83-84 (adapt plans as progress changes; track actual adherence vs intended schedule) + §11 (monthly-added content integrates into the broader system).

## Closeness: DRIFTING

Adding content works structurally (new subject merged, plan regenerated); preserving the student's history does not. `addSubjectToPlan` keeps only id/name/old dates and rebuilds everything else, discarding the adherence and pacing state the vision requires.

## Severity

Major — monthly-add journey resets progress semantics.

## Affected area

- Planner incremental subject add

## Description

`planner_service.dart:320-376` `addSubjectToPlan()` regenerates via `generatePlanFromSyllabus` and preserves only `planId/name/previous_plan_dates` (`:351-361`). Adherence history, redistributed minutes, manual rest-days, completed flags are not carried forward. Redistribution itself is narrow (`personal_learning_plan_service.dart:724-804` default 3 days, +50%/day cap, once/day guard, no-op when `remainingDays==0`) and `extendPlan:806-847` appends empty-topic days — so year-long misses mostly evaporate after a regen.

## Student impact

Student adds new monthly content; their adherence record, rest-days, and catch-up redistribution silently reset. Progress-vs-plan becomes fiction after the second month.

## Steps to reproduce

1. Build a plan, log adherence + rest-days + a redistribution.
2. `addSubjectToPlan(newSubject)` → plan regenerated.
3. Adherence/rest/redistribution state gone; only id/name/old-dates preserved.

## Expected per vision vs Actual

- **Expected:** incremental merge preserving adherence, rest-days, completed flags, redistribution; wider catch-up window for long plans.
- **Actual:** full regen with 3-field preservation; narrow redistribution; empty-topic extension.

## Code analysis (file:line)

- `lib/features/planner/services/planner_service.dart:320-376,930-934`.
- `lib/features/planner/services/personal_learning_plan_service.dart:724-847,895-983`.

## Solidification criteria

Monthly add preserves adherence/rest/completed/redistribution (test proves state survives regen); redistribution window scales with absence length; extension carries real topics, not empty days.
