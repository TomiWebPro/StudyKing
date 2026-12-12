# Workload Estimation Is Hardcoded 45min-per-Topic Ratio
Status: claimed by opencode-agent at 2026-10-12T13:45:57Z

**Severity:** major
**Affected area:** Planner — Long-Term Plans ("Learn X in N Days")
**Reported by:** codebase audit

## Description

The resolver (topo-sort, cycle check) is real, but `estimateWorkload()` is a
placeholder: `totalTopics * 45.0` minutes → ratio `clamp(0,3)`. It ignores
difficulty, prerequisites, mastery, and question counts, so "Learn Organic
Chemistry in 180 days" plans rest on a guess. Returns a ratio, not
hours/lessons/dates.

## Steps to reproduce

1. Create plans for easy vs hard syllabi with equal topic counts.
2. Observe identical workload estimates.

## Expected behavior

Difficulty/prereq/mastery-weighted estimate: hours, lesson count, dates,
confidence interval, recalibrated from actual pace.

## Actual behavior

`minutesPerTopic=45.0` hardcoded; ratio output.

## Code analysis

- `lib/features/planner/services/syllabus_resolver.dart:44-125` — real resolver.
- `lib/features/planner/services/syllabus_resolver.dart:254-265` — placeholder estimator.

## Suggested approach

1. Weight by topic difficulty/level, dependency depth, question counts, current mastery.
2. Return hours + lessons + date range + confidence; feed pace redistribution.
3. Calibrate from session durations; tests on easy-vs-hard syllabi.
