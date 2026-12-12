# Calendar view places every date under the wrong weekday (Sunday-first offset vs Monday-first headers)

## Severity
Medium — every date, rest-day shading, and milestone dot renders one column off (or six off for Sunday-start months).

## Affected area
Planner — `lib/features/planner/presentation/widgets/calendar_view_widget.dart` (`build`, `_buildDayHeaders`).

## Description
The grid offset and the weekday headers use conflicting week-start conventions:

- `build` (line 42) computes a **Sunday-first** column offset:
  ```dart
  final startWeekday = firstDay.weekday % 7;   // DateTime.weekday is Mon=1..Sun=7
  ```
  `weekday % 7` yields Sun=0, Mon=1, …, Sat=6.
- `_buildDayHeaders` (lines 129-135) builds **Monday-first** headers:
  ```dart
  final weekStart = now.subtract(Duration(days: now.weekday - 1));  // Monday
  final days = List.generate(7, (i) => DateFormat.EEEE(...).format(weekStart.add(Duration(days: i))));
  ```
  → columns are Mon, Tue, Wed, Thu, Fri, Sat, Sun.

Because the offset encoding (Sunday-first) does not match the header order (Monday-first), day 1 of the month is placed in the wrong column. For a month starting on Friday (`weekday=5`), `startWeekday=5` puts day 1 under the "Sat" column (should be "Fri"); for a Sunday-start month (`weekday=7`), `startWeekday=0` puts day 1 under the "Mon" column (off by six, should be "Sun"). Every subsequent date, rest-day shade, and milestone dot is misplaced by the same offset. The correct Monday-first offset is `firstDay.weekday - 1`.

## Steps to reproduce
1. Open the planner calendar for a month whose 1st is a Friday (or a Sunday).
2. Compare the column day 1 lands in against the Monday-first weekday headers.

**Expected vs Actual**

- **Expected:** day 1 renders under its actual weekday column (e.g. a Friday-start month's day 1 under "Fri").
- **Actual:** day 1 renders under the wrong column (Friday-start → "Sat"; Sunday-start → "Mon"), and every date is shifted accordingly.

## Code analysis
- `lib/features/planner/presentation/widgets/calendar_view_widget.dart:42` — `startWeekday = firstDay.weekday % 7` (Sunday-first encoding).
- `lib/features/planner/presentation/widgets/calendar_view_widget.dart:129-135` — `_buildDayHeaders` builds Monday-first headers (`now.weekday - 1`).
- Mismatch: the grid uses Sunday-first columns while the headers are Monday-first.

## Suggested approach
Use a Monday-first offset consistent with the headers:
```dart
final startWeekday = firstDay.weekday - 1;   // Mon=0 .. Sun=6
```
Add a widget/unit test that builds the calendar for a month with a known 1st-weekday and asserts day 1 is placed in the matching header column.
