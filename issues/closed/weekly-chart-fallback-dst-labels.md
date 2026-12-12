# WeeklyChart fallback day labels render Monday in the Sunday slot across a spring-forward

Status: claimed by tomi-agent:run at 2026-10-14T14:23:04Z
**Severity:** Low (cosmetic) — the empty-data fallback weekday
labels show Monday twice and no Sunday during 23:00–24:00 on
any day of a spring-forward week. Only rendered when
`weeklyTrend` is empty (no activity data), so the exposure is
limited to first-run / empty-state charts.

**Affected area:** Dashboard —
`lib/features/dashboard/presentation/widgets/weekly_chart.dart`
(`_fallbackDayLabels`).

## Description

`_fallbackDayLabels` derives the fallback week with
elapsed-time arithmetic:

```dart
final now = DateTime.now();
final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
return {
  for (var i = 0; i < 7; i++)
    DateFormat.E(localeName).format(startOfWeek.add(Duration(days: i))): 0,
};
```

A spring-forward transition makes that week's Sunday a 23h day,
so for an anchor in 23:00–24:00 of the week,
`startOfWeek.add(Duration(days: 6))` lands one hour past
midnight into Monday: the 7th label (Sunday slot) renders
"Mon". Since the map is keyed by the label, the result is six
entries — Monday twice would collide, leaving the map with
Mon..Sat only and no Sunday key.

Verified empirically with the identical arithmetic
(TZ=Europe/Berlin, anchor Monday 2026-03-23 23:30):
slot 6 = `2026-03-30 00:30:00.000`, `weekday == 1` (Monday).
Fall-back does not exhibit it (the 25h day shifts the slot back
to 22:30 of the correct Sunday).

## Steps to reproduce

1. In a DST-observing zone with no weekly trend data, open the
   dashboard during 23:00–24:00 on any day of a spring-forward
   week (e.g. 2026-03-23..29 in Europe/Berlin).
2. Read the fallback chart's weekday labels.

**Expected vs Actual**

- **Expected:** seven labels Mon..Sun, all zero.
- **Actual:** six labels Mon..Sat (Monday collides with the
  Sunday slot; Sunday is missing).

## Code analysis

- `lib/features/dashboard/presentation/widgets/weekly_chart.dart:14-21`
  — `now.subtract(Duration(days: now.weekday - 1))` and
  `startOfWeek.add(Duration(days: i))` are 24h Duration
  arithmetic on local timestamps; identical pattern to the
  calendar-view header bug (calendar-view-dst-weekday-header).

## Suggested approach

Construct the label dates with calendar arithmetic:

```dart
final now = DateTime.now();
final startOfWeek = DateTime(now.year, now.month, now.day - (now.weekday - 1));
return {
  for (var i = 0; i < 7; i++)
    DateFormat.E(localeName).format(
      DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day + i),
    ): 0,
};
```
