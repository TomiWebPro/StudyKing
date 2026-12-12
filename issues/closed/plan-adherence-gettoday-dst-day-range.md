# PlanAdherenceRepository.getToday uses a 24h day range — misses "today" metrics recorded on DST-transition days
Status: claimed by opencode-builder at 2026-10-11T17:25:24Z

## Severity
Low — on a fall-back day, adherence metrics recorded in the final local hour are missed, so today's plan adherence appears absent (0%) even though the metric row exists.

## Affected area
Planner data — `lib/core/data/repositories/plan_adherence_repository.dart` (`getToday`, lines 77-86).

## Description
`getToday` bounds the day with a fixed 24-hour span:

```dart
final today = DateTime.now();
final startOfDay = today.dateOnly;
final endOfDay = startOfDay.add(Timeouts.day);   // line 81 — exactly 24h, not next local midnight
final todayMetrics = filterBy((m) => m.studentId, studentId)
    .where((m) => m.date.isAfter(startOfDay) && m.date.isBefore(endOfDay));
```

`add(Duration(days: 1))` is absolute time; a fall-back local day is 25h long, so on the transition day `endOfDay` = 23:00 local. A `PlanAdherenceModel` recorded between 23:00 and midnight (`m.date` in that window) fails `isBefore(endOfDay)` and is excluded — `getToday` returns `null` and the dashboard/planner reports no adherence for a day that actually has a recorded metric. On a spring-forward day (23h) the opposite happens: `endOfDay` is the next day's 01:00, so a metric recorded in the next day's first hour is misattributed to today.

Same root cause class as the open `format-date-yesterday-dst-equality.md` (time_utils) and the newly filed `session-repository-getbydate-dst-day-range` issues, at an uncovered call site. The app supports `es` (Spain observes DST), so it is reachable.

## Steps to reproduce
1. Set the device timezone to a DST-observing zone (e.g. Europe/Madrid).
2. On the fall-back transition day, trigger plan-adherence recording between 23:00 and 24:00 local (e.g. complete a practice session that calls `recordActivity`).
3. Reopen the dashboard/planner on the same day: today's adherence metric is missing (shows 0%/no data) even though the metric was persisted.

**Expected vs Actual**

- **Expected:** any metric whose `date` falls on the current local calendar day is returned by `getToday`, on every day of the year.
- **Actual:** on fall-back days, metrics recorded in the last local hour are excluded; on spring-forward days, the next day's first-hour metrics are wrongly included.

## Code analysis
- `lib/core/data/repositories/plan_adherence_repository.dart:81` — `endOfDay = startOfDay.add(Timeouts.day)` (24h span).
- `lib/core/data/repositories/plan_adherence_repository.dart:82-84` — filter `isAfter(startOfDay) && isBefore(endOfDay)`, then `todayMetrics.first`.
- `lib/core/constants/timeouts.dart` — `Timeouts.day` is `Duration(days: 1)`.

## Suggested approach
Use a calendar-day bound: `final endOfDay = DateTime(startOfDay.year, startOfDay.month, startOfDay.day + 1);` and filter `!m.date.isBefore(startOfDay) && m.date.isBefore(endOfDay)`. Add a unit test with a metric dated 23:30 on a simulated 25-hour day asserting `getToday` returns it.
