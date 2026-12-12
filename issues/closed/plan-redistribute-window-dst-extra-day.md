# redistributeMissedWorkload includes one extra day after a spring-forward (elapsed-day difference on calendar midnights)

Status: claimed by opencode-agent at 2026-10-14T12:32:40Z
## Severity
Low–Medium — planner catch-up redistribution silently spreads
the missed workload over one day more than requested after a
spring-forward inside the window, so the total redistributed
minutes can exceed the missed minutes (over-redistribution).

## Affected area
`lib/features/planner/services/personal_learning_plan_service.dart`
(`redistributeMissedWorkload` day-window filter)

## Description
The filter that decides which future days receive
redistributed minutes compares two **local calendar
midnights** with elapsed-time arithmetic:

```dart
final dDay = day.date.dateOnly;
if (dDay.isAfter(todayStart) &&
    dDay.difference(todayStart).inDays <= redistributeDays &&
    !day.isRestDay) {
```

`DateTime.difference` measures elapsed time. When the span
between `todayStart` and `dDay` contains a spring-forward
(23h day), the elapsed difference is one hour short of a
whole number of days, so `.inDays` truncates one day short:
a day at calendar distance `redistributeDays + 1` measures
as `redistributeDays` and passes the `<= redistributeDays`
check. (After a fall-back the span is one hour long, `.inDays`
is correct, and the bug is absent — asymmetric.)

Verified by execution under `TZ=America/New_York`
(`todayStart = 2026-03-07`, spring-forward 2026-03-08,
`redistributeDays = 3`):

```
dDay=2026-03-08 (calendar +1d) -> measured inDays=1, included=true
dDay=2026-03-09 (calendar +2d) -> measured inDays=1, included=true
dDay=2026-03-10 (calendar +3d) -> measured inDays=2, included=true
dDay=2026-03-11 (calendar +4d) -> measured inDays=3, included=true   <-- should be excluded
dDay=2026-03-12 (calendar +5d) -> measured inDays=4, included=false
```

The redistribution therefore covers 4 days instead of 3.
`baseExtraPerDay` is computed as
`(missedMinutes / redistributeDays).ceil()` from the intended
window, so the total added across the (wider) actual window
can exceed `missedMinutes` — the student is assigned more
catch-up minutes than they missed.

Same DST class as the recently fixed heatmap / plan-progress
/ adherence bugs (commit 03190c3 "fix: daily activity heatmap
drops days across DST transitions"); the canonical fix
pattern already exists as `_calendarDayDiff` in
`lib/features/planner/providers/adherence_providers.dart:13-17`
(UTC-normalized midnights).

## Steps to reproduce
1. Set the device timezone to a DST-observing zone.
2. Create a plan, miss some minutes on days before the
   spring-forward transition (so `todayStart` is within a
   week before the transition).
3. Trigger catch-up redistribution with a fixed window
   (e.g. "redistribute over the next 3 days", the default
   `redistributeDays = 3`) shortly before the transition.
4. Inspect the plan's daily targets after redistribution.

**Expected vs Actual**

- **Expected:** exactly `redistributeDays` future days
  receive extra minutes.
- **Actual:** `redistributeDays + 1` days receive extra
  minutes when a spring-forward falls inside the window; the
  furthest unintended day gets a small extra load and the
  redistributed total can exceed the missed workload.

## Code analysis
- `lib/features/planner/services/personal_learning_plan_service.dart:761-764`
  — `dDay.difference(todayStart).inDays <= redistributeDays`
  with `dDay`/`todayStart` produced by `.dateOnly` (local
  calendar midnights): elapsed-time truncation across a
  23h transition day widens the window by one calendar day.
- `lib/features/planner/services/personal_learning_plan_service.dart:758`
  — `baseExtraPerDay = (missedMinutes / redistributeDays).ceil()`
  assumes the window is exactly `redistributeDays` days, so
  the wider window over-redistributes.
- Canonical fix pattern:
  `lib/features/planner/providers/adherence_providers.dart:13-17`
  (`_calendarDayDiff`: UTC-normalized midnights) and
  `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:10-16`
  (`_calendarDaysBetween`).

## Suggested approach
Compare calendar days instead of elapsed time — e.g. replace
the condition with a UTC-normalized day diff:

```dart
int _calendarDayDiff(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcA.difference(utcB).inDays;
}
...
if (dDay.isAfter(todayStart) &&
    _calendarDayDiff(dDay, todayStart) <= redistributeDays &&
    !day.isRestDay) {
```

(or `DateTime(dDay.year, dDay.month, dDay.day - redistributeDays).isAfter(todayStart)`).
Add a unit test in
`test/features/planner/services/personal_learning_plan_service_test.dart`
(or the existing redistribute test group) pinning dates
around a spring-forward (e.g. todayStart 2026-03-07,
`redistributeDays: 3`, America/New_York) asserting exactly 3
future days receive extra minutes. Run under
`TZ=America/New_York flutter test ...`.
