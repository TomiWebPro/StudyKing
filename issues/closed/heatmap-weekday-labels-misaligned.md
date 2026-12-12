# Daily activity heatmap weekday labels assume the grid starts on Monday
Status: claimed by ling-flash-agent at 2026-10-11T12:04:40Z

## Severity
Medium — the M/W/F row labels on the dashboard heatmap are wrong for ~6 of 7 possible first-activity weekdays, mislabeling every cell's weekday for users whose earliest activity was not on a Monday.

## Affected area
Dashboard UI — `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart` (`build`, lines 53-83).

## Description
The heatmap is a GitHub-style grid: columns are 7-day chunks and rows are days of the week, with fixed row labels:

```dart
final startDate = sorted.first.date.dateOnly;        // line 55 — earliest activity date, ANY weekday
...
for (var w = 0; w < weeksCount; w++) {
  final column = <DailyTrendEntry?>[];
  for (var d = 0; d < 7; d++) {
    final dayOffset = w * 7 + d;
    final date = startDate.add(Duration(days: dayOffset));   // line 65 — grid starts at startDate, not at a week boundary
    ...
  }
}

final dayLabels = [
  l10n.localeName == 'es' ? 'L' : 'M',   // row 0 — assumed Monday
  '',                                     // row 1 — Tuesday
  l10n.localeName == 'es' ? 'X' : 'W',   // row 2 — assumed Wednesday
  '',                                     // row 3 — Thursday
  l10n.localeName == 'es' ? 'V' : 'F',   // row 4 — assumed Friday
  '', '',                                  // rows 5-6 — Sat/Sun
];
```

Row `d` of every column contains the date `startDate + 7w + d`, i.e. the weekday of `startDate + d`. The labels only match reality when `startDate` happens to be a **Monday**. If the user's earliest activity was a Wednesday, row 0 (labeled "M") holds Wednesdays, row 2 (labeled "W") holds Fridays, etc. — every weekday label is off by `(startDate.weekday - Monday)` days. GitHub-style heatmaps align the first column to the start of the week; this grid never aligns to a week boundary.

## Steps to reproduce
1. Use the app on a device whose locale is `en` (or `es`), with activity history whose earliest date is not a Monday (e.g. first-ever session on a Thursday).
2. Open the dashboard and scroll to the daily activity heatmap.
3. Observe the left-side day labels: the row containing Thursday's cells is labeled "M", and the actual Monday cells (if any) appear in a different row.

**Expected vs Actual**

- **Expected:** row labels correspond to the actual weekday of the cells in that row (grid aligned so row 0 is Monday, or the locale's first weekday).
- **Actual:** labels are correct only when the earliest activity date is a Monday; otherwise every row is mislabeled by the weekday offset of the first activity.

## Code analysis
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:55` — `startDate = sorted.first.date.dateOnly` (arbitrary weekday, never snapped to a week boundary).
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:60-73` — grid cells are `startDate + w*7 + d`, so row `d` = weekday of `startDate + d`.
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:75-83` — fixed `dayLabels` indexed by row, assuming row 0 = Monday.
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:97-114` — labels rendered per row index.

## Suggested approach
Snap the grid start to the beginning of the week containing `startDate` (e.g. `startDate.subtract(Duration(days: startDate.weekday - DateTime.monday))` for a Monday-first grid, or use the locale's first weekday), and pad the first column's leading cells with `null`. Add a widget test with a fixed first-activity date on a non-Monday asserting the row label matches the cell's actual weekday.
