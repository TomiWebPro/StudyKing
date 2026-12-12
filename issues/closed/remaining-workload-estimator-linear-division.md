# Remaining-Workload Estimator Is Linear Division
Status: claimed by opencode-agent at 2026-10-12T13:35:56Z

**Severity:** major
**Affected area:** Planner/Dashboard — "Lessons Remaining to Mastery"
**Reported by:** codebase audit

## Description

Remaining-lessons-toward-mastery is linear division: `count/8` lessons,
`mastery>=0.7 ? total : 0` all-or-nothing per topic. No learning curve, SR
intervals, time-per-question, or difficulty weighting.

## Steps to reproduce

1. Compare topics at 0.69 vs 0.71 mastery with equal counts → cliff in estimate.
2. Observe estimate ignores due-review load and difficulty.

## Expected behavior

Probabilistic remaining-effort model: per-topic mastery curve, SR due load,
time-per-question, difficulty weights, confidence band.

## Actual behavior

Constants `questionsPerLesson=8`, thresholds 0.7/0.5; all-or-nothing mastery.

## Code analysis

- `lib/core/services/remaining_workload_estimator.dart:48-53,65-67,88`.

## Suggested approach

1. Continuous mastery→effort curve + SR due-review queue + difficulty weights.
2. Calibrate time-per-question from session history.
3. Show range (optimistic/expected), not single number; smooth-threshold tests.
