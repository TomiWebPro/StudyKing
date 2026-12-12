# Daily activity heatmap drops days across a DST transition

Status: claimed by ling-fix-agent at 2026-10-14T10:34:08Z
## Severity
Medium — after a DST transition, the dashboard heatmap silently drops the most recent day(s) of activity: the final grid cell renders empty or the trailing day is missing from the grid entirely, so a student's today/recent activity appears to have never happened.

## Affected area
Dashboard UI — `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart` (`build`, lines 53-80; `_computeMonthLabels`, line 285).

## Description
The heatmap grid math uses elapsed-time `Duration` arithmetic on local calendar midnights:

```dart
final startDate = firstActivity.subtract(
  Duration(days: firstActivity.weekday - DateTime.monday),
);                                      // line 60 — 24h multiples
final totalDays = endDate.difference(startDate).inDays + 1;  // line 64
...
final date = startDate.add(Duration(days: dayOffset));       // line 72
if (date.isAfter(endDate)) { column.add(null); }             // line 73
```

`DateTime.difference`/`add`/`subtract` measure **elapsed time**, not calendar days. On a 23h spring-forward day, a local-midnight-to-local-midnight span of N calendar days measures as N*24-1 hours, so:

1. `totalDays` truncates one day short per spring-forward in the span → `weeksCount = (totalDays / 7).ceil()` is too small → the trailing day(s), including **today**, fall outside the grid and are never rendered.
2. `startDate.add(Duration(days: k))` lands on 01:00 local time (not midnight) for cells on the far side of a spring-forward → `date.isAfter(endDate)` is true for today's cell → the cell is rendered `null` (empty) even though `dateMap` has that day's entry.

This is the same bug class already fixed across the codebase (e.g. `_calendarDayDiff` in `adherence_providers.dart`, `_isoWeekNumber` in `study_progress_tracker.dart`, `formatDate` in `time_utils.dart`); the heatmap is the remaining site that still uses elapsed-time arithmetic.

Reproduced with a standalone harness running the widget's verbatim grid logic under `TZ=America/New_York` (US spring-forward 2026-03-08):
- firstActivity = 2026-03-08, today = 2026-03-09: old code renders 7 cells (Mar 2–8) and **drops today (Mar 9) entirely**; calendar-correct code renders 14 cells with Mar 9 included.
- firstActivity = 2026-03-01, today = 2026-03-15: old code renders 21 cells but today's cell is `null`; fixed code renders Mar 15's entry.
Under UTC (no DST) old and fixed code agree, which is why this only bites users in DST-observing timezones.

## Steps to reproduce
1. Set the device timezone to one that observes DST (e.g. America/New_York, Europe/Berlin).
2. On the day immediately after a spring-forward transition, open the dashboard with activity recorded on the transition day and/or the day before (any history whose span crosses the transition).
3. Scroll to the "Daily Activity" heatmap.

**Expected vs Actual**

- **Expected:** every calendar day from the first activity through today has a cell; days with data render with their score color and a semantics label/tooltip.
- **Actual:** the day after a spring-forward, today's cell is either missing from the grid or rendered empty; the heatmap under-reports recent activity by up to a day (and by more for longer spans crossing multiple transitions).

## Code analysis
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:60-62` — `startDate` aligned with `subtract(Duration(days: ...))` (elapsed time, lands off-midnight across DST).
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:64` — `totalDays = endDate.difference(startDate).inDays + 1` truncates one hour per spring-forward, undercounting calendar days.
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:72-74` — grid cells built with `add(Duration(days: dayOffset))`; cells past a DST boundary land on 01:00 and fail the `isAfter(endDate)` guard → dropped/empty cells.
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:285` — `_computeMonthLabels` uses the same `add(Duration(days: i * 7))` pattern (month extraction is hour-insensitive, so labels are unaffected, but the arithmetic should be calendar-based for consistency).

## Suggested approach
Use calendar-day arithmetic, matching the established codebase pattern:
- Align `startDate` with `DateTime(firstActivity.year, firstActivity.month, firstActivity.day - (firstActivity.weekday - DateTime.monday))` (the local `DateTime` constructor normalizes day overflow and stays on midnight).
- Compute `totalDays` via UTC-normalized midnights: `DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays + 1` (same as `_calendarDayDiff` in `lib/features/planner/providers/adherence_providers.dart`).
- Build grid cells with `DateTime(startDate.year, startDate.month, startDate.day + dayOffset)`.
- Add a widget test with a fixed `now` spanning the 2026 US spring-forward (Mar 8 → Mar 9) asserting both days render semantics-labeled cells; in non-DST test environments it degrades to a contract test that every day from first activity through today renders.
