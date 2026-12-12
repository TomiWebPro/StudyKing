# Multi-subject plan creation averages durations while add-subject takes max — 12-subject plans silently truncated
Status: claimed by sk-vision-solidifier at 2026-10-19T22:10:04Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §100 (learn and track multiple syllabi simultaneously) + §73-84 (break long-term goals into manageable schedules; adapt as progress changes).

## Closeness: DRIFTING

Incremental add is correct (`max` + comment explaining averaging drops topics); initial multi-create still averages, so the first plan a 12-subject student builds is the wrong one. Hours are summed then clamped to 24h/day, silently under-provisioning. Ordering uses only the first subject's levels.

## Severity

Major — multi-syllabus plan math wrong on the creation path.

## Affected area

- Planner multi-syllabus creation

## Description

- Initial multi-create averages days but sums hours: `study_plan_tab.dart:128-129` `overallDays=sum~/length; overallHours=sum` → `generatePlanFromSyllabus(days:overallDays.clamp(1,365), hours:overallHours.clamp(1,24))`. 12×30d/2h → 30d/24h; mixed 7d+90d → ~48d truncating the long subject.
- Incremental add correctly uses max+sum (`planner_service.dart:331-336`, comment explicitly rejects averaging), same 24h clamp (`:339-340`).
- Deeper: plan orders by first subject only (`personal_learning_plan_service.dart:237-251` `subjectId=syllabusGoals.first.subjectId`; topics merged `:208-216` but sorted by first-subject levels `:884-893`).
- Milestones per single-subject roadmap only (`planner_service.dart:378-446` `numMilestones=(days/7).ceil().clamp(1,52)`); 12 subjects = 12 manual roadmaps; no multi roadmap.
- Input UI: `multi_syllabus_input.dart:89-184` unbounded entries, no duplicate-subject guard on this path (dup check exists only on add path, `planner_providers.dart:697`), whole-hour sliders on multi path (`pace_adjustment_card.dart:107-154`) with save+recompute per drag tick (`:205-211` → `updateSyllabusGoalHours:878-928`).

## Student impact

A 12-subject student creates one plan and gets averaged durations (long subjects truncated) and clamped hours (daily load under-provisioned), with ordering biased to the first subject. Fixing it later via add-subject uses different math than creation.

## Steps to reproduce

1. Multi-syllabus create with e.g. 7-day + 90-day subjects (or 12×30d).
2. Observe `overallDays=sum~/count` and `hours.clamp(1,24)` — long subject truncated, hours silently cut.
3. Compare with adding the same subject via `addSubjectToPlan` (max logic) — different result.

## Expected per vision vs Actual

- **Expected:** creation and add share one rule (max duration, summed hours with explicit over-capacity warning, all-subject ordering, duplicate guard).
- **Actual:** two inconsistent rules; creation averages, add takes max; clamp hides overload.

## Code analysis (file:line)

- `lib/features/planner/presentation/widgets/study_plan_tab.dart:89-119,128-137`.
- `lib/features/planner/services/planner_service.dart:331-340,378-446,878-928`.
- `lib/features/planner/services/personal_learning_plan_service.dart:208-251,884-893,920-968`.
- `lib/features/planner/presentation/widgets/multi_syllabus_input.dart:89-184`.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:92-154,205-224`.

## Solidification criteria

Multi-create and add-subject produce identical durations for identical inputs (max rule); hours overflow warns instead of silent clamp; duplicate subjects rejected on both paths; test covers 12-subject mixed-duration creation.
