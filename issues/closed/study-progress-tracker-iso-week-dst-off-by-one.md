# _isoWeekNumber is off-by-one for every week between DST transitions
Status: claimed by opencode-agent at 2026-10-13T15:59:09Z
**Severity:** major
**Affected area:** Dashboard — weekly trend week numbers (StudyProgressTracker._isoWeekNumber)
**Reported by:** codebase audit (finder pass)

## Description

`_isoWeekNumber` computes the ISO 8601 week number with
`thursday.difference(firstThursday).inDays ~/ 7`. `DateTime.difference`
returns **elapsed** time, not calendar days. Between the year's first
Thursday and any later Thursday after a spring-forward DST transition,
the elapsed time is exactly one hour short of a whole number of days, so
`inDays` truncates to `7k − 1` and `~/ 7` yields `k − 1` — one week too
few. The result is wrong for **every week from the spring-forward to the
fall-back transition** (~7 months/year in DST-observing zones). The
`date.add(Duration(days: n))` calls themselves also drift the time of
day (±1h) across transitions, compounding the elapsed-time error.

The project's own cross-check test masks the bug:
`_referenceIsoWeekNumber` (`test/core/services/study_progress_tracker_test.dart:218-228`)
uses the same elapsed-time approach
(`date.difference(DateTime(date.year, 1, 1)).inDays`), so the test
passes even though both computations are wrong.

Empirically verified (Dart, replicating the function exactly):

```
TZ in a DST-observing zone, 2026:
2026-04-01: buggy=13  true ISO week=14
2026-04-02: buggy=13  true ISO week=14
2026-06-15: buggy=24  true ISO week=25
2026-10-20: buggy=42  true ISO week=43
2026-11-05: buggy=45  true ISO week=45   (after fall-back, correct again)
```

## Steps to reproduce

1. Set the device to a DST-observing timezone (e.g. Europe/Berlin,
   America/New_York).
2. Between the spring-forward and fall-back dates, call
   `StudyProgressTracker.getWeeklyTrend(...)`.
3. Observe `weekNumber` is one less than the true ISO 8601 week number.

## Expected behavior

The week number matches ISO 8601 for every date, computed from calendar
days, not elapsed time.

## Actual behavior

`weekNumber` is off by one for every week between the DST transitions.

## Code analysis

- `lib/core/services/study_progress_tracker.dart:413-419` —
  `_isoWeekNumber` uses `thursday.difference(firstThursday).inDays`, an
  elapsed-time (DST-sensitive) difference.
- `weekNumber` flows into `WeeklyTrendEntry` (`dashboard_models.dart:110`)
  and both CSV exporters (`progress_export_service.dart:156` writes
  `${t['week']}-W${t['weekNumber']}`; `study_progress_tracker.dart:609`).
- `test/core/services/study_progress_tracker_test.dart:218-228` — the
  reference implementation shares the elapsed-time bug, masking it.

## Suggested approach

Compute the calendar-day difference via UTC midnights
(`DateTime.utc(y, m, d)`) so there is no DST in the arithmetic, e.g.
convert `date` to a UTC midnight first, then do the Thursday/first-Thursday
dance on the UTC values. Also fix
`_referenceIsoWeekNumber` in the test to use the same calendar-day method
so the cross-check remains valid in DST zones. Add regression tests that
assert the correct ISO week number for dates across a spring-forward
transition in a fixed DST timezone.
