# SessionAnalyticsWidget day-of-week buckets shift across DST transitions and drop the transition day

Status: claimed by opencode-agent at 2026-10-14T13:54:58Z
**Severity:** Medium — user-facing stats are wrong around DST:
in the first hour after midnight on the day following a
spring-forward (or fall-back) transition, every past weekday
bar is attributed the wrong day's sessions, the transition
day gets no bucket at all (its sessions silently vanish from
the "Sessions by Day of Week" chart), and Monday's bar is
polluted with the prior Monday's count.

**Affected area:** Sessions —
`lib/features/sessions/presentation/widgets/session_analytics.dart`
(`_getSessionCountByDayOfWeek`).

## Description

The aggregation loop steps back with elapsed-time arithmetic:

```dart
for (var i = 0; i < daysToShow; i++) {
  final date = now.subtract(Duration(days: i));   // ← 24h×i
  final dayName = DateFormat.E(localeName).format(date);
  counts[dayName] = (counts[dayName] ?? 0) +
      sessions.where((s) => s.startTime.isSameDay(date)).length;
}
```

`Duration(days: i)` is an absolute 24h×i span. A DST transition
makes the intervening calendar day 23h (spring-forward) or 25h
(fall-back), so whenever `now`/`asOf` sits within the first hour
after midnight on the day after a transition, `now.subtract(...)`
lands on 23:00/23:30 of the *previous* calendar day. With
`asOf = 2026-03-30 00:30` (Europe/Berlin, springs forward on
Sunday 2026-03-29) the loop buckets:

| i | computed date | label | should be |
|---|---|---|---|
| 0 | 2026-03-30 00:30 | Mon | Mon 3/30 |
| 1 | **2026-03-28 23:30** | Sat | **Sun 3/29** |
| 2 | 2026-03-27 23:30 | Fri | Sat 3/28 |
| … | … | … | … |
| 6 | 2026-03-23 23:30 | Mon | Mon 3/23 |

So Sunday 2026-03-29 has no bucket (its sessions are dropped
from the chart), every other weekday shows the previous day's
count under the wrong name, and the two Monday iterations
accumulate into one bar.

Verified empirically (TZ=Europe/Berlin):
`DateTime(2026, 3, 30, 0, 30).subtract(Duration(days: 1))`
→ `2026-03-28 23:30:00.000` (Saturday), not `2026-03-29`.
In a zone without DST (e.g. UTC) the arithmetic is accidentally
correct, so this is a DST-zone-only bug — same class as the
recently fixed adherence-summary, practice-screen and
session-repository DST bugs.

## Steps to reproduce

1. In a DST-observing zone, record sessions on Sunday
   2026-03-29 (the transition day) and on Saturday 2026-03-28.
2. Open the session tracker screen within the first hour after
   midnight on Monday 2026-03-30.

**Expected vs Actual**

- **Expected:** `Sun` bar = 1 (Sunday's sessions), `Sat` bar = 1,
  `Mon` bar = today's count only.
- **Actual:** no `Sun` key at all (Sunday's sessions vanish),
  `Sat` shows Saturday's count under the wrong label, `Mon`
  accumulates Sunday-shift pollution from the prior Monday.

## Code analysis

- `lib/features/sessions/presentation/widgets/session_analytics.dart:62`
  — `now.subtract(Duration(days: i))` is elapsed-time arithmetic
  on a wall-clock `now`; the bucket key and the `isSameDay`
  filter both derive from it.
- Same bug class already fixed with calendar-day construction in
  `lib/core/services/study_progress_tracker.dart:345-350`
  (`DateTime(today.year, today.month, today.day - (days - 1))`),
  `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:82-94`,
  and `lib/features/practice/presentation/screens/practice_screen.dart`.

## Suggested approach

Build each bucket date with calendar arithmetic:

```dart
final date = DateTime(now.year, now.month, now.day - i);
```

`isSameDay` and `DateFormat.E` only read the calendar fields, so
midnight buckets behave identically to the wall-clock values in
non-DST zones.

Add a regression test in
`test/features/sessions/presentation/widgets/session_analytics_test.dart`
pinning `asOf: DateTime(2026, 3, 30, 0, 30)` with sessions on
2026-03-28, 2026-03-29 and 2026-03-30: the chart must contain
`data['Sun'] == 1`, `data['Sat'] == 1`, `data['Mon'] == 1` (the
pre-fix code has no `Sun` key at all).
