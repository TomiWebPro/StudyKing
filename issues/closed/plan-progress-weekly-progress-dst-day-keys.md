# Plan weekly progress zeroes planned/actual minutes for 6 days after any DST transition

Status: claimed by agent-ling-1791972143 at 2026-10-14T10:02:23Z
**Severity:** Medium — user-facing wrong data: the study-plan
week view (`planProgressProvider` → `weeklyProgress`) reports
`plannedMinutes = 0` and `actualMinutes = 0` for every day
between "today" and the next DST transition boundary after any
transition.

**Affected area:** Planner —
`lib/features/planner/providers/plan_providers.dart`
(`planProgressProvider`, lines 74-97).

## Description

The 7-day loop builds each day key with elapsed-time arithmetic
and compares it against calendar midnights:

```dart
for (var i = 6; i >= 0; i--) {
  final day = todayStart.subtract(Duration(days: i));  // 24h×i
  ...
  if (dDay == day) { pMin = dp.targetMinutes; ... }    // calendar midnight
  ...
  if (rDay == day) { aMin += r.actualMinutes; }
}
```

`todayStart` is a true local midnight (`now.dateOnly`), but
`todayStart.subtract(Duration(days: i))` lands on 23:00
(spring-forward side) or 01:00 (fall-back side) of the target
calendar day for every `i` whose span contains a transition, so
`dDay == day` / `rDay == day` (millisecond equality against
`dateOnly` midnights) is false and the day is emitted with zero
planned/actual minutes.

## Steps to reproduce

1. In a DST-observing zone (e.g. Europe/Berlin), open the plan
   week view on Monday 2026-03-30 (the day after the 2026-03-29
   spring-forward) with a plan that has targets and adherence
   records for Mar 23-29.

**Expected vs Actual**

- **Expected:** `weeklyProgress` entries for Mar 23-29 carry the
  plan's `targetMinutes` and the recorded `actualMinutes`.
- **Actual:** all six previous days report `plannedMinutes = 0`,
  `actualMinutes = 0` (only today matches).

## Code analysis

- `lib/features/planner/providers/plan_providers.dart:76` —
  `todayStart.subtract(Duration(days: i))`: elapsed-time span.
- `lib/features/planner/providers/plan_providers.dart:80-81,
  87-88` — comparisons against `dp.date.dateOnly` /
  `r.date.dateOnly` calendar midnights.
- Same class as the fixed
  `lib/core/data/repositories/session_repository.dart:244-247`
  and the (open) `study-progress-tracker-daily-trend-dst-dropped-days`
  issue; `adherence_providers.dart` has the identical bug in its
  weekly trend (open issue
  `adherence-summary-dst-elapsed-day-arithmetic`).

## Suggested approach

Build the 7 day keys with calendar arithmetic:

```dart
final day = DateTime(todayStart.year, todayStart.month, todayStart.day - i);
```

Add a unit test in
`test/features/planner/providers/plan_providers_test.dart` with a
fixed "today" the day after a spring-forward (e.g. Europe/Berlin
2026-03-30) and plan/record dates in the previous 6 days; expect
each day's planned/actual minutes to be non-zero.
