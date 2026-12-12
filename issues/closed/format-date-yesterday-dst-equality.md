# `formatDate` compares `Duration` equality for "yesterday" — wrong on DST-transition days
Status: claimed by ling-agent at 2026-10-11T15:15:47Z

## Severity
Low — on the day after a daylight-saving transition in DST-observing timezones (e.g. `es` → Spain/CET), a session from yesterday is displayed with its raw date instead of the localized "Yesterday" label.

## Affected area
Core utils / i18n — `lib/core/utils/time_utils.dart` (`formatDate`, lines 62-78).

## Description
`formatDate` decides "yesterday" with exact `Duration` equality:

```dart
final diff = today.difference(sessionDate);   // line 72
if (diff == Timeouts.day) {                   // line 73 — Timeouts.day == Duration(days: 1) == exactly 24h
  return l10n?.yesterday ?? 'Yesterday';
}
```

`today` and `sessionDate` are both `DateTime` local midnights (`dateOnly`, lines 66-68). `DateTime.difference` returns the **actual elapsed time** between the two instants, which is not always 24 hours: on a DST spring-forward day, consecutive local midnights are 23 hours apart (fall-back: 25 hours). For example, in Europe/Madrid, Sunday 2025-03-30 00:00 → Monday 2025-03-31 00:00 is 23 hours, so `diff == Duration(days: 1)` is `false` and the "Yesterday" branch is skipped — the label falls through to `DateFormat.yMd(localeName).format(date)` (line 77) and shows the numeric date. The app supports `es` (see `l10n.yaml`), whose primary locale (Spain) observes DST, so this is reachable by real users.

The robust check is `diff.inDays == 1` (calendar-day difference), which is unaffected by the hour shift.

## Steps to reproduce
1. Set the device timezone to a DST-observing zone (e.g. Europe/Madrid) and locale to `es`.
2. Create a study session yesterday (the day before a DST transition) and open the session history / any screen using `formatDate` (e.g. session list, lesson list).
3. Observe: yesterday's session shows its numeric date (e.g. "30/3/2025") instead of "Ayer".

**Expected vs Actual**

- **Expected:** a session exactly one calendar day old displays the localized "Yesterday" label on every day of the year, including DST transition days.
- **Actual:** on the day after a spring-forward/fall-back transition, the elapsed-time difference is 23/25 h, the `== Timeouts.day` check fails, and the raw date is shown.

## Code analysis
- `lib/core/utils/time_utils.dart:72-75` — `diff == Timeouts.day` exact-equality check.
- `lib/core/constants/timeouts.dart:10` — `Timeouts.day` is `Duration(days: 1)` (exactly 24 h).
- `lib/core/utils/time_utils.dart:66-68` — `today`/`sessionDate` are local-midnight `DateTime`s; `difference` yields elapsed wall-clock-adjusted time.
- `lib/core/utils/time_utils.dart:77` — fallthrough renders the raw localized date.

## Suggested approach
Replace the equality check with a calendar-day comparison:
```dart
final diff = today.difference(sessionDate);
if (diff.inDays == 1 && diff.inHours < 48) {
  return l10n?.yesterday ?? 'Yesterday';
}
```
(`inDays == 1` alone suffices for the one-day-ago case; the `inHours < 48` guard keeps the semantics tight for future-dated inputs.) Add a unit test that constructs two local midnights 23 hours apart (simulating a spring-forward day) and asserts `formatDate` returns the "Yesterday" label.
