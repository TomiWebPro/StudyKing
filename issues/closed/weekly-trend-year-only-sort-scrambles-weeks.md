# getWeeklyTrend Sorts By Calendar Year Only; Unstable Sort Scrambles Same-Year Weeks
Status: claimed by studyking-fixer at 2026-10-13T04:35:42Z (took over from opencode-agent, stale)
**Severity:** minor (latent — deterministic at large windows)
**Affected area:** Dashboard — Weekly Activity Trend / CSV exports
**Reported by:** inline finder pass (sk-finder rules)

## Description

`StudyProgressTracker.getWeeklyTrend` generates the trend list in
correct most-recent-first order (loop index `i = 0` is the current
week, `i` increasing goes back in time), then re-sorts it with:

```dart
trend.sort((a, b) => (b['week'] as int).compareTo(a['week']));
```

The sort key is the **calendar year** of each week's start date.
Every week inside the same year compares equal, and Dart's
`List.sort` is not stable, so same-year weeks are arbitrarily
reordered whenever the unstable sort path engages.

Verified on the current SDK (Dart 3.13.5): a list with **34 or
more equal-key elements is scrambled 100% deterministically**
(lists ≤ 33 keep insertion order; the same input always produces
the same scrambled output).

## Steps to reproduce

1. Call `getWeeklyTrend(104)` (the public API accepts any
   `weeks`; a 104-week window always contains a ≥52-week
   same-year partition on every calendar date).
2. Inspect the returned order: entries are no longer in
   most-recent-first order within a year.

## Expected behavior

Trend entries stay in the generated most-recent-first order.
`WeeklyChart` labels bars by list index (`"this week"`,
`"1 week ago"`, …), and the CSV exporters
(`exportComprehensiveCSV`, `exportProgressCSV`) write rows in
list order — a scrambled list puts the wrong week's data under
the wrong label/row.

## Actual behavior

Year-only key + unstable sort reorders same-year weeks
deterministically for partitions of ≥34 weeks. Current call
sites pass 4 and 8 weeks (below the 34 threshold, so they
happen to be safe today), but the defect is in the code path
and triggers for any caller using a window of ~34+ weeks.

## Code analysis

- `lib/core/services/study_progress_tracker.dart:269` — the
  year-only sort.
- `lib/features/dashboard/presentation/widgets/weekly_chart.dart:70-76`
  — index-based week labels assume most-recent-first order.
- `lib/core/services/progress_export_service.dart:117` and
  `lib/core/services/study_progress_tracker.dart:573` — CSV
  consumers that emit rows in list order.

## Suggested approach

Remove the redundant sort: the generation loop already produces
the correct most-recent-first order, so the sort can only
destroy ordering. (A correct re-sort would need a recency key
the entries do not carry; deletion is the minimal fix.)
