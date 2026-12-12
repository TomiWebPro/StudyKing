# MasteryCalculationService day-since metrics use elapsed 24h periods, not calendar days, across DST

Status: claimed by opencode-builder-3170785 at 2026-10-14T15:06:22Z
## Severity

Medium — wrong mastery metrics (forgetting risk, readiness score,
review urgency) for up to a full day after every DST transition.

## Affected area

`lib/core/services/mastery_calculation_service.dart` — the core
mastery computation used by mastery graph, readiness scoring, and
"lessons needing review" prioritization.

## Description

Three helpers bucket the age of the last attempt on calendar-day
semantics (0 / 1 / 3 / 7 / 14 days, 30-day decay) but compute the
day count with elapsed-time truncation:

- `_updateForgettingRisk` (line 99): `now.difference(lastAttempt).inDays`
- `_recencyScore` (line 119): `now.difference(lastAttempt).inDays`
- `_updateReviewUrgency` (line 150): `now.difference(lastAttempt).inDays`

`difference().inDays` truncates elapsed hours to whole 24h periods.
A DST spring-forward makes one calendar day only 23h long, so a
1-calendar-day gap can be 23 elapsed hours → `inDays == 0`, and a
3-calendar-day gap spanning the transition is 71h → `inDays == 2`.
The service then treats yesterday's attempt as if it happened today.

This is the same bug class already fixed in `StudentIdService`,
`EngagementScheduler`, the adherence providers, the session
repository, and the daily-activity heatmap (see git log); this file
was missed.

## Steps to reproduce

1. Record an attempt for a topic at Fri 2026-03-27 23:00.
2. Have a DST spring-forward fall inside the window (a 23h calendar
   day), then record another attempt at Mon 2026-03-30 01:00.
3. Inspect the updated `MasteryState`.

## Expected vs Actual

- Expected: the gap is 3 calendar days → `_recencyScore` bucket
  `<= 3` (0.7), `_updateReviewUrgency` bucket `<= 3`
  (0.5 + forgettingRisk * 0.2), forgetting-risk decay over 3 days.
- Actual: elapsed time is 49h → `inDays == 2` → the 2-day buckets
  are used. Worse, a 1-calendar-day gap of 23h computes as
  `inDays == 0`: recency 1.0 instead of 0.9, review urgency 0.1
  instead of 0.3, and zero forgetting-risk decay — the topic looks
  freshly studied and is deprioritized for review.

## Code analysis

- `lib/core/services/mastery_calculation_service.dart:99` —
  `_updateForgettingRisk` elapsed-day count feeds the 30-day
  retention decay.
- `lib/core/services/mastery_calculation_service.dart:119` —
  `_recencyScore` buckets (0/1/3/7/14) drive 20% of the readiness
  score.
- `lib/core/services/mastery_calculation_service.dart:150` —
  `_updateReviewUrgency` buckets drive review prioritization.
- Correct pattern already in-repo: `_calendarDayDiff` in
  `lib/core/services/student_id_service.dart:15`,
  `lib/core/services/engagement_scheduler.dart:53`,
  `lib/features/planner/providers/adherence_providers.dart:16`,
  `lib/features/planner/services/personal_learning_plan_service.dart:33`
  (UTC-normalized `DateTime.utc(a.year, a.month, a.day)` diff).

## Suggested approach

Add the same `_calendarDayDiff` helper (UTC-normalized calendar-day
difference) and use it in the three helpers. Take an optional
`Clock` (SystemClock default, like `StudentIdService`) so the DST
behavior is testable with a fixed clock. Add unit tests in
`test/core/services/mastery_calculation_service_test.dart` covering
a spring-forward-like 23h span and a fall-back-like 25h span.
