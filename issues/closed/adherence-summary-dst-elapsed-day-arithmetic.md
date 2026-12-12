# Adherence summary streaks and weekly trend use elapsed-time day arithmetic — streaks break and trend zeroes out across DST

Status: claimed by opencode-agent at 2026-10-14T09:43:31Z
**Severity:** Medium — user-facing stats are wrong around DST:
`currentStreak` breaks to 1 on the day after a spring-forward,
`bestStreak` undercounts any run spanning one, and the 7-day
`weeklyTrend` shows 0.0 for the previous 6 days after any
transition.

**Affected area:** Planner —
`lib/features/planner/providers/adherence_providers.dart`
(`adherenceSummaryProvider`).

## Description

The day aggregation (lines 43-62) correctly keys by calendar
midnights (`record.date.dateOnly`), but the streak walk and the
weekly trend use **elapsed-time** arithmetic on those midnights:

1. **`currentStreak` walk** (line 75): `now.difference(day).inDays`
   truncates elapsed time. On the day after a spring-forward,
   yesterday is 23h away → `daysDiff == 0`, but the continuation
   test (line 85) expects `anchorOffset + currentStreak == 1`.
   With good adherence on Mar 8-11 (US zone, transition
   2024-03-10) and a record today, the walk breaks after today →
   `currentStreak = 1` instead of 4.
2. **`bestStreak` run test** (line 100):
   `day.difference(previousDay).inDays == 1` fails across a
   spring-forward (23h → `inDays == 0`), so a 4-day good run
   spanning the transition reports `bestStreak = 3`.
3. **`weeklyTrend`** (line 116): `now.subtract(Duration(days: i))`
   lands on 23:00/01:00 of the target calendar day, so the
   `r.date.dateOnly == day` filter (line 118) matches nothing for
   every day on the far side of a transition — the chart shows
   today's value and 0.0 for the previous 6 days (both
   spring-forward and fall-back).

## Steps to reproduce

1. In a DST-observing zone, have good adherence (score >= 0.5) on
   4 consecutive days spanning the spring-forward transition, with
   a record today.
2. Open the planner adherence summary.

**Expected vs Actual**

- **Expected:** `currentStreak = 4`, `bestStreak = 4`, and a
  7-day trend where each day shows its mean score.
- **Actual:** `currentStreak = 1`, `bestStreak = 3`, trend
  `[today, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]` after a transition.

## Code analysis

- `lib/features/planner/providers/adherence_providers.dart:75` —
  `now.difference(day).inDays` is elapsed-time truncation.
- `lib/features/planner/providers/adherence_providers.dart:100` —
  `day.difference(previousDay).inDays == 1` on local midnights.
- `lib/features/planner/providers/adherence_providers.dart:116` —
  `now.subtract(Duration(days: i))` vs `r.date.dateOnly` (line
  118) calendar-midnight comparison.
- Same class as the fixed
  `lib/core/data/repositories/session_repository.dart:244-247`
  (calendar-day step `DateTime(y, m, d - i)`); the 6c2fa6a fix
  for record-vs-day conflation did not make the arithmetic
  DST-safe.

## Suggested approach

- Streak walk: compare calendar dates instead of elapsed
  differences — e.g. compute each candidate day as
  `DateTime(now.year, now.month, now.day - k)` and match
  `day == candidate`, or compare `day.year/month/day` fields.
- `bestStreak`: replace the `inDays == 1` test with a
  calendar-day adjacency test (`DateTime(day.year, day.month,
  day.day - 1) == previousDay`).
- `weeklyTrend`: build the 7 day keys with calendar arithmetic
  (`DateTime(now.year, now.month, now.day - i)`).

Add unit tests in
`test/features/planner/providers/adherence_providers_test.dart`
with fixed dates around a spring-forward (e.g. Europe/Berlin
2026-03-29/30): 4 good days spanning the transition →
`currentStreak = 4`, `bestStreak = 4`; trend entries for the 6
previous days non-zero.
