# `getWeeklyTrend` week windows overlap, double-counting boundary-day attempts
Status: claimed by ling-agent at 2026-10-11T12:23:40Z

**Severity:** minor
**Affected area:** Core analytics — `lib/core/services/study_progress_tracker.dart` (`getWeeklyTrend`)
**Reported by:** codebase audit

## Description

Each weekly bucket is selected with a ±1-day slop:

```dart
for (var i = 0; i < weeks; i++) {
  final weekStart = now.subtract(Duration(days: i * 7 + 6));
  final weekAttempts = allAttempts.where((a) {
    return a.timestamp.isAfter(weekStart.subtract(Timeouts.day)) &&
           a.timestamp.isBefore(now.subtract(Duration(days: i * 7)).add(Timeouts.day));
  }).toList();
```

For week `i` the window is `(now-(7i+7)d, now-(7i-1)d)`; for week `i+1` it is `(now-(7i+14)d, now-(7i+6)d)`. The two windows overlap on the band `(now-(7i+7)d, now-(7i+6)d)` — a full day where an attempt is counted in **both** consecutive weeks. Additionally week 0's window extends to `now+1d`, counting future-dated attempts (clock skew).

The weekly accuracy/attempt counts displayed on the dashboard trend and exported in progress reports are therefore inflated on boundary days.

## Steps to reproduce

1. Seed attempts with timestamps inside the overlap band between two consecutive weeks (e.g. 6.5 days ago).
2. Call `getWeeklyTrend(4)` (dashboard trend / progress export).

**Expected vs Actual**

- **Expected:** each attempt counted in exactly one week bucket (disjoint windows).
- **Actual:** attempts in the ±1-day boundary band are counted in two adjacent weeks; week 0 also counts attempts up to 1 day in the future.

## Code analysis

- `lib/core/services/study_progress_tracker.dart:170-177` — `weekStart.subtract(Timeouts.day)` / `now.subtract(...).add(Timeouts.day)` produce overlapping windows.
- Consumers: `lib/features/dashboard/services/dashboard_service.dart:91-100` (`getWeeklyTrend(8)`), `lib/core/services/progress_export_service.dart:116` (trend in exports).

## Suggested approach

Use half-open, disjoint windows: `a.timestamp.isAfter(start) && !a.timestamp.isAfter(end)` with `start = now - (7i+7)d`, `end = now - 7i*d` (or `isBefore(end)` for `i>0`). Add a unit test with attempts exactly on the boundary day asserting the attempt appears in exactly one bucket and the per-week counts sum to the total.
