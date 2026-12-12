# Calendar view weekday headers render Monday in the Sunday slot across a spring-forward

Status: claimed by opencode-fixer at 2026-10-14T14:04:53Z
**Severity:** Low (cosmetic) — during 23:00–24:00 on any day of
a spring-forward week, the 7th weekday header (the Sunday slot)
renders "Mon" instead of "Sun", so the header row shows Monday
twice and no Sunday.

**Affected area:** Planner —
`lib/features/planner/presentation/widgets/calendar_view_widget.dart`
(`_buildDayHeaders`).

## Description

`_buildDayHeaders` derives the week with elapsed-time
arithmetic:

```dart
final now = DateTime.now();
final weekStart = now.subtract(Duration(days: now.weekday - 1));
final days = List.generate(7, (i) {
  final date = weekStart.add(Duration(days: i));
  return DateFormat.EEEE(l10n.localeName).format(date);
});
```

A spring-forward transition makes the Sunday of that week a 23h
day, so `weekStart.add(Duration(days: 6))` lands one hour past
midnight into Monday for any anchor in 23:00–24:00 of that week.

Verified empirically (TZ=Europe/Berlin, week of the 2026-03-29
transition, anchor Monday 2026-03-23 23:30):
slot 6 = `2026-03-30 00:30:00.000`, `weekday == 1` (Monday) —
the Sunday slot renders Monday's name. Slots 0–5 are unaffected
(the drift only accumulates across the transition). The
fall-back direction does not exhibit it (the 25h day shifts the
slot back to 22:30 of the correct Sunday).

## Steps to reproduce

1. In a DST-observing zone, open the planner calendar during
   23:00–24:00 on any day of a spring-forward week
   (e.g. 2026-03-23..29 in Europe/Berlin).
2. Read the weekday header row.

**Expected vs Actual**

- **Expected:** headers Mon, Tue, Wed, Thu, Fri, Sat, Sun.
- **Actual:** Mon, Tue, Wed, Thu, Fri, Sat, **Mon** (no Sun).

## Code analysis

- `lib/features/planner/presentation/widgets/calendar_view_widget.dart:131-137`
  — `now.subtract(Duration(days: now.weekday - 1))` and
  `weekStart.add(Duration(days: i))` are 24h Duration
  arithmetic on local timestamps.
- Same class as the fixed
  `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart`
  (calendar-day construction) and the recently fixed
  adherence/practice DST bugs. Note the grid *offset* itself was
  already fixed to Monday-first (closed issue
  calendar-view-weekday-offset-mismatch); only the header labels
  remain DST-unsafe.

## Suggested approach

Construct the header dates with calendar arithmetic:

```dart
final now = DateTime.now();
final weekStart = DateTime(now.year, now.month, now.day - (now.weekday - 1));
final days = List.generate(7, (i) {
  final date = DateTime(weekStart.year, weekStart.month, weekStart.day + i);
  return DateFormat.EEEE(l10n.localeName).format(date);
});
```
