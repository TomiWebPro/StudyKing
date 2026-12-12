# Practice screen activity streak skips the DST transition day (elapsed-day subtraction on a calendar midnight)

Status: claimed by agent-ling at 2026-10-14T12:07:26Z
## Severity
Medium — user-facing stat is wrong in every DST-observing timezone:
the "practice streak" on the practice screen miscounts any streak
that spans a DST transition (undercounts when the transition day
had activity, overcounts when it did not).

## Affected area
`lib/features/practice/presentation/screens/practice_screen.dart`
(`_loadActivityStats`, inline streak computation)

## Description
The streak loop walks back from `today = now.dateOnly` (a local
calendar midnight) using elapsed-time arithmetic:

```dart
final today = now.dateOnly;
int streak = 0;
for (var i = 0; i < 365; i++) {
  final day = today.subtract(Duration(days: i));   // 24h x i
  final hasActivity = sessions.any((s) =>
      s.startTime.isSameDay(day) && s.completed) ||
      (allMastery.any((ms) => ms.lastAttempt.isSameDay(day)));
  ...
}
```

`Duration(days: i)` is an absolute 24h×i span. Across a
spring-forward transition the span from `today` to the target
calendar day is one hour short of a whole number of days, so
`subtract` lands on 23:00 of the day *before* the target: the
`DateTime` year/month/day fields name the wrong calendar day.
Consequences for every `today` after a spring-forward:

- the transition day itself is **never tested** (for i where the
  span contains the transition, the computed day is one day early),
- every older day is tested **one calendar day early**,
- with fall-back the same span is one hour long, so the computed
  day is correct again (asymmetric bug).

This is the exact class of bug already fixed in
`session_repository.dart` (closed issue
`session-repository-consecutive-study-days-dst-off-by-one`,
calendar-day step `DateTime(y, m, d - i)`) and in
`adherence_providers.dart` (`_calendarDayDiff`, UTC-normalized
midnights) — the practice screen's inline streak was never given
the same fix.

Verified by execution under `TZ=America/New_York` (Dart,
`DateTime(2026, 3, 10)` as today, US spring-forward 2026-03-08):

```
i=0 -> 2026-03-10 (ok)
i=1 -> 2026-03-09 (ok)
i=2 -> 2026-03-07 (expected 2026-03-08 — transition day skipped)
i=3 -> 2026-03-06 (expected 2026-03-07)
streak with activity on 03-08, 03-09, 03-10 => 2 (expected 3)
```

## Steps to reproduce
1. Set the device timezone to a DST-observing zone (e.g.
   America/New_York, Europe/Berlin).
2. Have completed practice sessions (or mastery attempts) on the
   DST transition day and the day after it (e.g. 2026-03-08 and
   2026-03-09 in a US zone), but not on the day *before* the
   transition.
3. Open the practice screen on the day after the transition
   (2026-03-09/10) and read the practice streak.

**Expected vs Actual**

- **Expected:** the streak counts the transition day (3 in the
  verified example: 03-08, 03-09, 03-10).
- **Actual:** the transition day is skipped and the check for
  "2 days ago" tests the day before it instead, so the streak
  reports 2. Conversely, a student who studied on the day before
  the transition but not on the transition day gets an
  over-counted streak (the loop never tests the missed transition
  day and keeps counting through it).

## Code analysis
- `lib/features/practice/presentation/screens/practice_screen.dart:219`
  — `final today = now.dateOnly;` local calendar midnight anchor.
- `lib/features/practice/presentation/screens/practice_screen.dart:222`
  — `today.subtract(Duration(days: i))`: elapsed-time 24h×i span
  lands off the intended calendar day whenever the span contains a
  DST transition (23:00 after spring-forward → previous day's
  date fields).
- `lib/features/practice/presentation/screens/practice_screen.dart:223-225`
  — `isSameDay` compares year/month/day, so the shifted `day`
  silently matches the wrong day's sessions/mastery.
- Correct pattern already in the codebase:
  `lib/core/data/repositories/session_repository.dart` (calendar
  day step `DateTime(y, m, d - i)`) and
  `lib/features/planner/providers/adherence_providers.dart:13-17`
  (`_calendarDayDiff` on UTC-normalized midnights).

## Suggested approach
Build the candidate days with calendar arithmetic instead of
elapsed-time subtraction, e.g.
`final day = DateTime(today.year, today.month, today.day - i);`
(the local `DateTime` constructor normalizes day overflow), or
reuse the `_calendarDayDiff` UTC-normalization pattern. Add a
regression test in
`test/features/practice/presentation/screens/` pinning `now` to a
fixed date just after a spring-forward (e.g. America/New_York
2026-03-10) with activity on the transition day, asserting the
streak counts it. Run under a DST-observing TZ
(`TZ=America/New_York flutter test ...`).
