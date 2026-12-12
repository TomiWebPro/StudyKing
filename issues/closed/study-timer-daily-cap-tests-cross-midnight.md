# StudyTimer daily-cap tests construct "today" sessions that cross midnight

Status: claimed by opencode-agent at 2026-10-12T22:59:20Z
**Severity:** major (test-suite failure — 2 failing tests)
**Affected area:** Sessions — StudyTimerService daily cap tests
**Reported by:** inline finder pass (flutter test, 2026-10-13 ~00:50 local)

## Description

`flutter test` fails with 2 real failures, but only when the suite runs
in the first 100 minutes after local midnight:

- `StudyTimerService daily cap - isDailyCapExceededMidSession includes
  the current session elapsed time toward the cap`
- `StudyTimerService daily cap - isDailyCapExceededMidSession current
  session tips the total over the cap`

The fixtures model "already studied today" as
`startTime: DateTime.now().subtract(const Duration(minutes: 100))`.
When the suite runs between 00:00 and 01:40 local time, that startTime
lands on the previous calendar day. `FakeSessionRepository.getByDate`
(used by `getTodayStats`) filters sessions to the current calendar day,
so the 100-minute session is silently dropped: `totalMs` comes back 0
and only the in-progress session's elapsed time (20/25 min) counts
against the 120-minute cap — the assertion `isTrue` gets `false`.

## Steps to reproduce

1. Run `flutter test test/features/sessions/services/study_timer_service_test.dart`
   between 00:00 and 01:40 local time.
2. Observe the two `isDailyCapExceededMidSession` tests fail
   (Expected: true, Actual: false).
3. Run the same command later in the day — they pass.

## Expected behavior

Fixtures representing "studied today" must have a startTime that is
guaranteed to fall within the current calendar day, so the tests are
time-of-day independent.

## Actual behavior

`DateTime.now().subtract(Duration(minutes: 100))` crosses midnight for
runs in the first 100 minutes of the day; the session is excluded from
today's stats and the cap math sees only the live session.

## Code analysis

- `test/features/sessions/services/study_timer_service_test.dart:487,504`
  — the two failing 100-minute fixtures.
- `test/features/sessions/services/study_timer_service_test.dart:457,473,532,547`
  — same latent pattern with a 5-minute window (fails 00:00–00:05).
- `test/features/sessions/services/study_timer_service_test.dart:34-40`
  — `FakeSessionRepository.getByDate` day-boundary filter that drops
  yesterday-starting sessions.
- `lib/features/sessions/services/study_timer_service.dart:97-115`
  — `isDailyCapExceededMidSession` itself is correct (verified: adds
  `_elapsedMs` to today's persisted total and compares `>= cap`).

## Suggested approach

Clamp the fixture startTime to the current calendar day (e.g. a small
`_todayAgo(Duration)` helper that falls back to just after local
midnight when `now - ago` would cross the day boundary) and use it for
all six "today" fixtures in the daily-cap groups. Leave the intentional
older-than-7-day fixtures (weekly stats tests) untouched.
