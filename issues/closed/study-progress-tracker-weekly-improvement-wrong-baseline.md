# getWeeklyTrend computes improvement against the current week, not the previous period
Status: claimed by sk-fixer-inline at 2026-10-13T15:31:10Z
**Severity:** major
**Affected area:** Dashboard — weekly trend (StudyProgressTracker.getWeeklyTrend)
**Reported by:** codebase audit (finder pass)

## Description

`getWeeklyTrend` builds its entries most-recent-first (`i = 0` is the
current week) and computes each entry's `improvement` inline as
`_calculateImprovement(weekAttempts, trend.isNotEmpty ? trend.first : {})`.
At iteration `i`, `trend.first` is always the **i = 0 entry — the
current (most recent) week** — not the previous/adjacent week.

Consequences:
- **Current week (i = 0):** `trend` is empty, so improvement is always
  `0.0`. The most important row never gets a real delta.
- **i = 1:** computes `acc(week1) − acc(currentWeek)` = *older minus
  newer* → sign inverted relative to the passage of time.
- **i ≥ 2:** computes `acc(weeki) − acc(currentWeek)` → every historical
  week is compared against the current week instead of the adjacent week,
  so the values are arbitrary multiples of the total drift, not
  week-over-week change.

This violates the field's documented contract: the generated l10n docs
describe the CSV column as "improvement percentage over previous period"
(`app_localizations.dart:4865`), and `WeeklyTrendEntry.improvement`
(`dashboard_models.dart:92`) is a user-facing model field.

## Steps to reproduce

1. Answer questions with accuracy rising over three weeks
   (e.g. 25% → 75% → 90%, oldest to newest).
2. Call `StudyProgressTracker.getWeeklyTrend(3)`.
3. Observe the `improvement` values.

Repro (replicating the loop + `_calculateImprovement` exactly):

```
accuracy 25% → 75% → 90% (oldest → newest)
trend (newest first): [90% (current), 75%, 25%]
output improvement:   [0.0, -15.0, -65.0]   // attached to [2w ago, 1w ago, CURRENT]
expected improvement: [0.0, +50.0, +15.0]   // current=+15 (90−75), 1w-ago=+50 (75−25), 2w-ago=0
```

A student who is steadily improving sees `0.0` for the current week and
negative improvement for every past week.

## Expected behavior

`improvement` for each week is the accuracy change over the **previous
(older) period**: `acc(week) − acc(week before it)`. The current week is
compared against one week ago; the oldest week has no earlier period and
is `0.0`.

## Actual behavior

Every week is compared against the current week; the current week is
always `0.0`; signs are inverted for rising accuracy.

## Code analysis

- `lib/core/services/study_progress_tracker.dart:264` —
  `'improvement': _calculateImprovement(weekAttempts, trend.isNotEmpty ? trend.first : {})`
  passes `trend.first` (the current-week entry) as the "previous" week.
- `lib/core/services/study_progress_tracker.dart:393-406` —
  `_calculateImprovement(currentWeek, previousWeek)` is correct in
  isolation; it is fed the wrong reference.
- `lib/core/services/progress_export_service.dart:156` — exports
  `t['improvement']` into the weekly CSV.
- `lib/features/dashboard/data/models/dashboard_models.dart:92,110` —
  `WeeklyTrendEntry.improvement` is user-facing.
- No test asserts `getWeeklyTrend` improvement values, so the bug is
  unmasked.

## Suggested approach

Compute improvement in a post-loop pass over the newest-first `trend`,
pairing each entry with the adjacent **older** entry
(`acc[i] − acc[i+1]`), with the oldest entry left at `0.0`. Store the
raw per-week accuracy during the loop so the delta is not computed from
the rounded integer percent. Remove the now-unused
`_calculateImprovement` helper. Add regression tests in
`test/core/services/study_progress_tracker_test.dart` covering a
multi-week rising-accuracy trend (current week gets a real positive
delta, past weeks get week-over-week deltas, oldest week is 0).
