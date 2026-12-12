# Roadmap edit dialog remaining-days pre-fill uses elapsed 24h periods, not calendar days, across DST

Status: claimed by sk-vision-solidifier at 2026-10-19T23:53:37Z (took over from sk-fix, stale)
## Severity

Low — off-by-one in a UI pre-fill that only matters when the
roadmap edit window spans a DST spring-forward transition and
the user saves unchanged.

## Affected area

`lib/features/planner/presentation/planner_screen.dart` —
`_showCreateRoadmapDialog` (lines 73-75), the edit-roadmap
dialog "Days" field pre-fill.

## Description

The edit dialog pre-fills the "Days" field with the remaining
days until the roadmap target:

```dart
final remainingDays = existing?.targetCompletionDate
    ?.difference(DateTime.now())
    .inDays;
```

`difference().inDays` truncates elapsed hours to whole 24h
periods. A DST spring-forward makes one calendar day only 23h
long, so a 31-calendar-day window containing one transition is
31*24-1 = 743 elapsed hours and `inDays == 30`. The field
pre-fills one day short; saving it unchanged re-anchors
`targetCompletionDate` to now+30 (per `PlannerService.updateRoadmap`'s
`now.add(Duration(days: days))`), moving the deadline a day
earlier than the user saw.

This is the same bug class the repo has fixed in
`MasteryCalculationService`, `ReadinessScorer`,
`StudentIdService`, `EngagementScheduler`, the adherence
providers, the session repository, the daily-activity heatmap,
the mastery progress card, and the ISO-week calculator (all use
a UTC-normalized `_calendarDayDiff`; see git log). The dialog's
pre-fill source (remaining vs lifetime) was fixed in commit
b48447a, but the arithmetic was not.

## Steps to reproduce

1. Create a roadmap whose `targetCompletionDate` is 31 calendar
   days away at the same time of day, with a DST spring-forward
   inside the window.
2. Open the roadmap card's menu → Edit.
3. Observe the "Days" field.

## Expected vs Actual

- Expected: the field pre-fills 31 (calendar days remaining);
  saving unchanged preserves the deadline exactly.
- Actual: the field pre-fills 30 (elapsed 24h periods); saving
  unchanged moves the deadline one day earlier.

## Code analysis

- `lib/features/planner/presentation/planner_screen.dart:73-75`
  — pre-fill computes `targetCompletionDate!.difference(DateTime.now()).inDays`
  (elapsed-time truncation).
- Correct pattern already in-repo: `_calendarDayDiff` in
  `lib/features/planner/providers/adherence_providers.dart:16`,
  `lib/features/planner/services/personal_learning_plan_service.dart:34`,
  `lib/features/practice/services/readiness_scorer.dart:16`
  (UTC-normalized `DateTime.utc(a.year, a.month, a.day)` diff).

## Suggested approach

Add a private UTC-normalized `_calendarDayDiff` helper (or reuse
the pattern) in `planner_screen.dart` and compute the pre-fill
with it, keeping the existing `< 0 → 0` clamp. Add a unit test in
`test/features/planner/presentation/planner_screen_test.dart`
(placement table: `lib/features/*/presentation/*.dart`) covering
a spring-forward-like 23h span: a target 31 calendar days away
but 743 elapsed hours must pre-fill 31, not 30.
