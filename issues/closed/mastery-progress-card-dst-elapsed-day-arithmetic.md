# MasteryProgressCard days-since-update uses elapsed 24h periods, not calendar days, across DST

Status: claimed by opencode-builder at 2026-10-14T15:29:56Z
## Severity

Medium — the dashboard "stale mastery data" badge is
suppressed for up to a full day after every DST
spring-forward, its warning severity escalates late, and the
user-facing "N days ago" count undercounts by one.

## Affected area

`lib/features/dashboard/presentation/widgets/mastery_progress_card.dart`
— the Mastery overview card on the dashboard (also reused
per-syllabus).

## Description

The card computes the age of the mastery snapshot with
elapsed-time truncation (line 55-57):

```dart
final daysSinceUpdate = lastUpdated != null
    ? DateTime.now().difference(lastUpdated).inDays
    : -1;
```

`difference().inDays` truncates elapsed hours to whole 24h
periods, but every consumer in this widget treats the value
as a calendar-day count:

- line 94: `if (daysSinceUpdate >= 3)` — shows the "data may
  be stale" info badge.
- lines 100/109/111/119: `daysSinceUpdate >= 7` — escalates
  the badge to error color + warning icon.
- line 117: `l10n.mentorDaysAgo(daysSinceUpdate)` — the
  user-facing "N days ago" label.

A DST spring-forward makes one calendar day only 23h long,
so a 3-calendar-day gap spanning the transition is 47-71h →
`inDays == 1..2` and the staleness badge never appears; a
7-calendar-day gap computes as 6 and the warning-severity
escalation is delayed a full day; the "N days ago" text
undercounts by one.

This is the same bug class already fixed in
`MasteryCalculationService`, `StudentIdService`,
`EngagementScheduler`, the adherence providers, the daily
activity heatmap, and the weekly chart (see git log); this
widget was missed.

## Steps to reproduce

1. Have the mastery snapshot's `lastUpdated` at Fri
   2026-03-27 23:00.
2. Let a DST spring-forward fall inside the window (a 23h
   calendar day) and open the dashboard at Sun
   2026-03-29 22:00 (47h elapsed, 2 calendar days) — or at
   Mon 2026-03-30 01:00 (49h elapsed, 3 calendar days).
3. Observe the Mastery overview card.

## Expected vs Actual

- Expected (3-calendar-day gap at Mon 01:00): the
  "3 days ago" stale badge is shown (info severity).
- Actual: elapsed time is 49h → `inDays == 2` → the
  `>= 3` gate fails and no staleness badge is rendered; the
  user gets no "data may be stale" signal for a full day.
  Same for the `>= 7` warning escalation and the
  `mentorDaysAgo` count.

## Code analysis

- `lib/features/dashboard/presentation/widgets/mastery_progress_card.dart:55`
  — elapsed-day count feeding the `>= 3` / `>= 7` gates and
  the localized day count.
- Correct pattern already in-repo: `_calendarDaysBetween`
  in
  `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:15`
  and `_calendarDayDiff` in
  `lib/core/services/mastery_calculation_service.dart`
  (UTC-normalized `DateTime.utc(a.year, a.month, a.day)`
  diff), plus the optional `asOf`/`now` anchor seam used by
  `WeeklyChart`, `SessionAnalyticsWidget`, and
  `CalendarViewWidget` for testability.

## Suggested approach

Add the same UTC-normalized calendar-day diff helper and use
it for `daysSinceUpdate`, and take an optional `asOf`
DateTime anchor (defaulting to `DateTime.now()`, the same
seam as `WeeklyChart.asOf`) so the DST behavior is testable
in a widget test. Add regression tests in
`test/features/dashboard/presentation/widgets/mastery_progress_card_test.dart`
covering a spring-forward-like 23h span (3-calendar-day gap
must show the stale badge and "3 days ago") and a
fall-back-like 25h span.
