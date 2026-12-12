# Pace adjustment card "Estimated finish" drifts across DST (elapsed-day arithmetic)

Status: claimed by issue-fixer at 2026-10-14T20:00:13Z
## Severity
Medium — the user-facing "Estimated finish" date can be off by one
calendar day when the plan's first daily-plan date is late in the
evening on the eve of a spring-forward (or fall-back) transition.

## Affected area
Planner — `lib/features/planner/presentation/widgets/pace_adjustment_card.dart`
(`_estimateCompletionDate`, used by the single-subject `build` path).

## Description
`_estimateCompletionDate` advances the anchor date with elapsed-time
arithmetic:

```dart
DateTime _estimateCompletionDate(DateTime startDate, double hoursPerDay, int totalMinutes) {
  if (hoursPerDay <= 0) return startDate;
  final daysNeeded = (totalMinutes / (hoursPerDay * 60)).ceil();
  return startDate.add(Duration(days: daysNeeded));   // <-- elapsed 24h×n
}
```

The anchor is `firstPlanDate` = `dailyPlans.first.date` (falling back to
`generatedAt`). Plan generation dates daily plans with
`addCalendarDays(now, day - 1)` (commit 596a1ea), which **preserves the
generation time-of-day** — so a plan generated at, say, 23:30 carries a
23:30 anchor. `DateTime.add(Duration(days: n))` adds 24n *elapsed* hours;
across a DST transition a local calendar day is 23h (spring-forward) or 25h
(fall-back), so the elapsed sum lands on the wrong local calendar date.

Concretely, in America/New_York: `DateTime(2026, 3, 7, 23, 30)` (EST)
`.add(Duration(days: 1))` == `2026-03-09 00:30 EDT` — it skips the
2026-03-08 transition day entirely, so a 1-day plan's "Estimated finish"
reads March 9 instead of March 8.

This is the same bug class fixed in commit 596a1ea ("planner date
generation uses calendar-day arithmetic across DST"), which introduced
`addCalendarDays` in `lib/core/utils/time_utils.dart` and applied it at
nine sites — but the pace adjustment card's estimated-finish computation
was not among them.

## Steps to reproduce
1. Set the device timezone to one that observes US DST (e.g. America/New_York).
2. Generate a single-subject study plan at 23:30 on 2026-03-07 (the eve of
   the 2026-03-08 spring-forward), with total minutes that yield a finish
   date spanning 2026-03-08.
3. Open the planner pace adjustment card and read the "Estimated finish" date.

**Expected vs Actual**

- **Expected:** the finish date names the calendar day that is
  `daysNeeded` days after the plan's first date (e.g. 2026-03-08 for a
  1-day plan from a 2026-03-07 anchor).
- **Actual:** the finish date is one calendar day late (e.g. 2026-03-09),
  because the elapsed 24h crosses the +1h spring-forward shift.

## Code analysis
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:191-195`
  — `_estimateCompletionDate` returns `startDate.add(Duration(days: daysNeeded))`
  (elapsed-time arithmetic; the bug).
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:50-52`
  — `firstPlanDate` comes from `dailyPlans.first.date` / `generatedAt`, which
  keep the generation time-of-day.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:58,85`
  — `estEndDate` is formatted with `DateFormat.yMd(...)` and shown to the user
  as `l10n.estimatedFinish(...)`.
- `lib/core/utils/time_utils.dart:118-120` — the existing `addCalendarDays`
  helper (wall-clock local construction, normalizes day overflow) is the
  correct primitive, already used by the planner/roadmap date generation.

## Suggested approach
Replace the elapsed-time `startDate.add(Duration(days: daysNeeded))` in
`_estimateCompletionDate` with `addCalendarDays(startDate, daysNeeded)`
(import `package:studyking/core/utils/time_utils.dart`). Add a regression
test in `test/features/planner/presentation/widgets/pace_adjustment_card_test.dart`
following the existing DST-test pattern: guard with a
`_zoneObserves2026UsSpringForward()` check, anchor a single-subject plan at
`DateTime(2026, 3, 7, 23, 30)`, and assert the rendered finish date is the
2026-03-08 calendar day (not 2026-03-09).
