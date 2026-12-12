# getDailyTrend drops every activity day in the DST band (~4 months/year) — dashboard heatmap shows false "no activity"

Status: claimed by opencode-agent at 2026-10-14T09:23:15Z
**Severity:** High — user-facing wrong data: the dashboard
daily-activity heatmap (`getDailyTrend(365)`) silently drops
every attempt/session on days between the two DST transitions
(~126 days in America/New_York, verified by emulation), so
studied days render as empty cells.

**Affected area:** Core — `lib/core/services/study_progress_tracker.dart`
(`getDailyTrend`, lines 334-348), consumed by
`lib/features/dashboard/providers/dashboard_data_providers.dart:103`
→ `DailyActivityHeatmap`.

## Description

`getDailyTrend` builds its day-window keys with **elapsed-time**
arithmetic but looks up attempts/sessions by **calendar**
midnights:

```dart
final cutoff = today.subtract(Duration(days: days - 1)); // 24h×N
for (var i = 0; i < days; i++) {
  final day = cutoff.add(Duration(days: i));             // 24h×i
  dayMap[day] = {...};
}
for (final a in allAttempts) {
  final day = a.timestamp.dateOnly;                      // true midnight
  if (dayMap.containsKey(day)) { ... }                    // millis equality
}
```

`DateTime` equality compares milliseconds, and
`cutoff.add(Duration(days: i))` lands on 23:00 (after
spring-forward) or 01:00 (after fall-back) for every day whose
span to `today` contains a transition, so `containsKey` is
`false` and the attempt/session is silently discarded.

## Steps to reproduce

1. In a DST-observing zone (e.g. America/New_York), set "today"
   to 2026-06-15 and call `getDailyTrend(365)`.
2. Add an attempt dated 2026-01-15 (between the 2025-11-02
   fall-back and the 2026-03-08 spring-forward).
3. Read the entry for 2026-01-15.

**Expected vs Actual**

- **Expected:** the 2026-01-15 entry reports `attempts = 1`.
- **Actual:** `attempts = 0` — the attempt is dropped. Verified
  by emulation (`tz` package, America/New_York): only 239 of
  365 calendar days match; 2025-11-03 and 2026-01-15 attempts
  miss (`containsKey=false`), 2026-03-10 and 2026-06-14 match.
  Same for `focusSeconds`/`sessions` (lines 361-371).

## Code analysis

- `lib/core/services/study_progress_tracker.dart:336` —
  `today.subtract(Duration(days: days - 1))`: elapsed-time span,
  not a calendar-day step.
- `lib/core/services/study_progress_tracker.dart:340` —
  `cutoff.add(Duration(days: i))`: same; keys are shifted
  ±1h from true midnights across transitions.
- `lib/core/services/study_progress_tracker.dart:351,362` —
  `a.timestamp.dateOnly` / `s.startTime.dateOnly` produce true
  local midnights (`DateTime(y, m, d)`), which never equal the
  shifted keys.
- The sibling `getWeeklyTrend` already takes an injectable `now`
  for DST-zone tests (line 219) and `SessionRepository` already
  uses calendar arithmetic for the same class of bug
  (`lib/core/data/repositories/session_repository.dart:244-247`,
  closed issue `session-repository-consecutive-study-days-dst-off-by-one`);
  `getDailyTrend` was never given the same fix.

## Suggested approach

Use calendar-day arithmetic (same pattern as
`session_repository.dart:247`):

```dart
final cutoff = DateTime(today.year, today.month, today.day - (days - 1));
for (var i = 0; i < days; i++) {
  final day = DateTime(cutoff.year, cutoff.month, cutoff.day + i);
  ...
}
```

Also add the injectable `now` parameter (as in `getWeeklyTrend`,
line 218-232) so tests can pin fixed DST-zone dates.

Add a regression test in
`test/core/services/study_progress_tracker_test.dart` under
`group('getDailyTrend')`: pin `now` to a fixed date inside the
DST window (e.g. Europe/Berlin 2026-06-15), add attempts on
dates between the fall-back and spring-forward transitions
(e.g. 2025-11-03, 2026-03-10) plus a control date, and expect
each day's entry to count them. Run under a DST-observing TZ
(`TZ=Europe/Berlin flutter test ...`) to catch the regression.
