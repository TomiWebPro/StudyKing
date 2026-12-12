# Weekly-trend CSV export labels the week column with the calendar month number
Status: claimed by opencode-agent at 2026-10-11T12:35:52Z

## Severity
Low — mislabeled/wrong-units data in the exported CSV

## Affected area
Core services — `lib/core/services/progress_export_service.dart` (`exportComprehensiveCSV`); data source: `lib/core/services/study_progress_tracker.dart` (`getWeeklyTrend`)

## Description
The "Weekly Trend" section of the comprehensive CSV writes each row's week label as:

```dart
'${t['week']}-W${t['month']}'
```

But in the trend map produced by `getWeeklyTrend`, `'week'` holds `weekStart.year` and `'month'` holds `weekStart.month` (the **calendar month**, 1-12) — not an ISO week number. So a week starting in October is exported as `2026-W10`, which reads as "week 10 of 2026" when it may actually be ISO week 41. The CSV column header is `Week`, so the exported data is mislabeled.

## Steps to reproduce
1. Record practice attempts on a date whose month number differs from its ISO week number (e.g. any date in October = month 10, typically ISO week 40-44).
2. Export the comprehensive CSV (Session history → export → comprehensive CSV).
3. Read the `=== Weekly Trend ===` section.

**Expected vs Actual**

- **Expected:** the `Week` column contains a real week identifier (e.g. ISO week `2026-W41`), or at minimum a date.
- **Actual:** the column contains `<year>-W<month>`, e.g. `2026-W10` for October data — the month number presented as a week number.

## Code analysis
- `lib/core/services/progress_export_service.dart:155` — `'${t['week']}-W${t['month']}'` builds the label from the `month` field.
- `lib/core/services/study_progress_tracker.dart:212-214` — the trend map is populated with `'week': weekStart.year, 'month': weekStart.month` — there is no week-number field at all.
- `lib/core/services/study_progress_tracker.dart:540` — `study_progress_tracker.dart`'s own CSV export (`exportStudyDataCSV`/similar) repeats the same `'${item['week']}-W${item['month']}'` labeling.

## Suggested approach
Either (a) add a real ISO week number to the trend map (e.g. `intl.DateFormat('ww').format(weekStart)` or compute ISO week manually) and use it in both CSV exports, or (b) change the label to an unambiguous date range (`weekStart` → `weekStart + 6 days`). Add a unit test with a trend entry for a known date (e.g. 2026-10-05) asserting the exported week cell is not the month number.
