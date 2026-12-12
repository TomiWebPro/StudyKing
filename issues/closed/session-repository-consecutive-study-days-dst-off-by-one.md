# getConsecutiveStudyDays drifts off by one day across DST transitions

Status: claimed by opencode-agent-2 at 2026-10-14T05:52:43Z
**Severity:** medium
**Affected area:** Sessions — `lib/core/data/repositories/session_repository.dart`
**Reported by:** inline finder pass (sk-finder rules)

## Description

`SessionRepository.getConsecutiveStudyDays()` computes the expected
study day as `today.subtract(Duration(days: i))`
(`session_repository.dart:244`) where `today = _clock.now().dateOnly`
(calendar midnight). `Duration(days: i)` is an absolute 24h×i span,
so on the day after a DST transition the subtraction lands on
23:00 (spring-forward) or 01:00 (fall-back) of the previous day —
which can never equal the stored `studyDays` entries, since those are
calendar midnights from `s.startTime.dateOnly` (line 238). The
equality check at line 245 fails and the streak counter stops early.

## Steps to reproduce

1. In a DST-observing timezone, complete a study session today and
   one yesterday, where yesterday was a DST-transition day.
2. Call `getConsecutiveStudyDays()`.

**Expected vs Actual**

- **Expected:** 2 (two consecutive calendar days with study activity).
- **Actual:** 1 — the streak breaks across the transition.

Consumers: `mentor_wellbeing_service.dart:185-186` and
`mentor_context_builder.dart:284-285` (daily-streak shown in mentor
context and wellbeing nudges).

## Code analysis

- `session_repository.dart:244` — `final expected =
  today.subtract(Duration(days: i));` (absolute 24h arithmetic).
- Contrast with the repo's own DST-safe pattern in `getByDate()`
  (lines 39-42), which builds the next calendar day directly with
  `DateTime(start.year, start.month, start.day + 1)` — the same
  fix class as the closed `session-repository-getbydate-dst-day-range`
  and `plan-adherence-gettoday-dst-day-range` issues.

## Suggested approach

Use calendar-day arithmetic:
`final expected = DateTime(today.year, today.month, today.day - i);`
Add a unit test with a fake `Clock` whose "today" is the day after a
simulated spring-forward (a timezone where local midnights are 23h
apart is hard to simulate directly; instead assert the expected-day
construction is calendar-based, e.g. via a test that stubs study days
at calendar midnights and a now() that exercises the subtraction).
