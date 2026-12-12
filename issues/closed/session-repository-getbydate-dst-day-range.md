# SessionRepository.getByDate uses a 24h day range — misses/double-counts sessions on DST-transition days
Status: claimed by ling-agent at 2026-10-11T16:18:10Z

## Severity
Low-medium — on the two daylight-saving transition days per year in DST-observing timezones, "today" session stats are wrong: sessions recorded in the last local hour (fall-back) vanish from all date queries, and sessions recorded in the first local hour after a spring-forward are counted twice.

## Affected area
Core data — `lib/core/data/repositories/session_repository.dart` (`getByDate`, lines 37-47). Downstream: dashboard "today" stats (`lib/features/dashboard/services/dashboard_service.dart:110`, `lib/features/dashboard/providers/dashboard_data_providers.dart:124`), mentor wellbeing/context (`lib/features/mentor/services/mentor_wellbeing_service.dart:68`, `lib/features/mentor/services/mentor_context_builder.dart:182`), and internal `SessionRepository` queries (`:109`, `:151`, `:157`, `:175`).

## Description
`getByDate` computes the day range with a fixed 24-hour span:

```dart
final start = date.dateOnly;
final end = start.add(Timeouts.day);          // line 40 — Timeouts.day == Duration(days: 1) == exactly 24h
final filtered = all.where((s) =>
    s.startTime.isAfter(start.subtract(Timeouts.second)) &&
    s.startTime.isBefore(end)).toList();
```

`DateTime.difference`/`add` operate on **absolute** time, but a DST-transition local day is 23h (spring-forward) or 25h (fall-back) long, so `start + 24h` is not the next local midnight:

- **Fall-back day** (25h, e.g. Europe/Madrid 2025-10-26): `end` = 23:00 local. A session starting 23:30 is `isBefore(end)`-false, so it is excluded from that day's query — and it is also before the next day's `start - 1s`, so it is excluded from the next day's query too. The session is **invisible to every `getByDate` query**.
- **Spring-forward day** (23h, e.g. Europe/Madrid 2025-03-30): `end` = next day 01:00 local. A session starting next-day 00:30 passes this day's `isBefore(end)` **and** the next day's `isAfter(start - 1s)` — it is **double-counted** in two days' "today" stats.

The app supports `es` (Spain observes DST), so this is reachable by real users. The robust fix is a calendar-day comparison (e.g. compare `dateOnly`s, or use `end = start.add(Duration(days: 1))` replaced by the next local midnight via `DateTime(start.year, start.month, start.day + 1)`).

This is the same root cause class as the open `format-date-yesterday-dst-equality.md` issue (which covers `time_utils.formatDate`), but at an uncovered, data-affecting call site: `getByDate` decides which sessions count toward "today".

## Steps to reproduce
1. Set the device timezone to a DST-observing zone (e.g. Europe/Madrid) and locale to `es`.
2. **Fall-back:** on 2025-10-26 record a session starting at 23:30 local. Open the dashboard / session stats for 2025-10-26 (and 2025-10-27): the session appears in neither day's totals.
3. **Spring-forward:** on 2025-03-30 record a session starting at 00:30 local on 2025-03-31. Query both 2025-03-30 and 2025-03-31: the session is counted in both days.

**Expected vs Actual**

- **Expected:** each session is attributed to exactly the local calendar day it started on, on every day of the year.
- **Actual:** on fall-back days the last local hour's sessions are dropped from all queries; on spring-forward days the next day's first hour is counted in both days.

## Code analysis
- `lib/core/data/repositories/session_repository.dart:40` — `end = start.add(Timeouts.day)` (24h, not next local midnight).
- `lib/core/data/repositories/session_repository.dart:42-44` — range filter `isAfter(start - 1s) && isBefore(end)`.
- `lib/core/constants/timeouts.dart` — `Timeouts.day` is `Duration(days: 1)`.
- Callers relying on it for "today": `dashboard_service.dart:110`, `dashboard_data_providers.dart:124`, `mentor_wellbeing_service.dart:68`, `mentor_context_builder.dart:182`.

## Suggested approach
Replace the 24h span with a calendar-day bound, e.g. `final end = DateTime(start.year, start.month, start.day + 1);` (next local midnight, DST-safe) and filter with `!s.startTime.isBefore(start) && s.startTime.isBefore(end)`. Add a unit test constructing sessions around a simulated 23h/25h day boundary and asserting each session is returned by exactly one day's `getByDate`.
