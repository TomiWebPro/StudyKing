# Engagement scheduler revision and welcome-back nudges count elapsed 24h periods, not calendar days — nudges suppressed or a day late across DST

Status: claimed by opencode-agent at 2026-10-14T13:27:36Z
**Severity:** Medium — user-facing engagement nudges are wrong
around DST transitions: the revision nudge ("it has been N days
since you practiced X") is **suppressed for a full day** after a
spring-forward (a 3-calendar-day gap computes as 2 elapsed days,
below the `>= 3` threshold), and the welcome-back backfill nudge
fires up to 24h late with an undercounted day count. The nudge
severity (`>= 7` → high) and the localized `{days}` counts in the
messages are affected the same way.

**Affected area:** Core —
`lib/core/services/engagement_scheduler.dart`
(`getRevisionNudges`, `_backfillMissedChecks`).

## Description

Both day counts are computed with elapsed-time arithmetic on raw
timestamps, so any 23h/25h calendar day (DST transition) shifts
the truncated `inDays` result:

1. **`getRevisionNudges`** (line 566):
   `DateTime.now().difference(state.lastAttempt).inDays`. In a
   DST-observing zone, an attempt on Fri 2026-03-27 10:00 checked
   on Mon 2026-03-30 10:00 (Europe/Berlin, spring-forward
   2026-03-29) spans 71h → `inDays == 2`, so the `daysSince >= 3`
   gate does not fire and the student gets the review nudge a day
   late; `nudgeRevision(daysSince, ...)` would also report 2.
2. **`_backfillMissedChecks`** (line 201):
   `now.difference(lastRun).inDays`. The app last ran Sat
   2026-03-28 09:00 and is next opened Mon 2026-03-30 09:00:
   47h elapsed → `missedDays == 1`... the `>= 2` gate fires only
   once 48h have elapsed, i.e. a full day later than the 2
   calendar days the user actually missed, and
   `_l10n.welcomeBackDays(missedDays)` undercounts.

Same bug class as the already-fixed calendar-day bugs
(`session-repository-consecutive-study-days-dst-off-by-one`,
`adherence-summary-streaks-count-records-not-days`), which all
moved to UTC-normalized calendar-date comparison.

## Steps to reproduce

1. In a DST-observing zone, record a practice attempt on
   Fri 2026-03-27 10:00 for a weak topic.
2. On Mon 2026-03-30 10:00 (after the 2026-03-29 spring-forward),
   run the daily engagement check (`getRevisionNudges`).

**Expected vs Actual**

- **Expected:** `daysSince = 3` (calendar days), the revision
  nudge fires with `nudgeRevision(3, topic)`.
- **Actual:** `daysSince = 2` (71h elapsed), the nudge is
  suppressed; it only fires on Tue 2026-03-31.

Verified by executing the arithmetic under `TZ=Europe/Berlin`:
`elapsed inDays=2 (threshold>=3 -> SUPPRESSED), calendar days=3
(-> FIRES)`; fall-back sanity (`2026-10-24 → 2026-10-27`) yields
3 for both, so the fix must not inflate counts.

## Code analysis

- `lib/core/services/engagement_scheduler.dart:566` —
  `DateTime.now().difference(state.lastAttempt).inDays`
  (elapsed-time truncation on a timestamp).
- `lib/core/services/engagement_scheduler.dart:201` —
  `now.difference(lastRun).inDays` (same, for the backfill
  welcome-back nudge).
- The class reads `DateTime.now()` directly (lines 198, 566), so
  the clock cannot be fixed in tests — `SessionRepository` already
  uses the `Clock`/`SystemClock` injection pattern
  (`lib/core/utils/clock.dart`) for the same reason.
- Established fix pattern: `_calendarDayDiff` via
  `DateTime.utc(y, m, d)` normalization in
  `lib/features/planner/providers/adherence_providers.dart:13-17`
  and `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:12-16`.

## Suggested approach

- Add a top-level `_calendarDayDiff(DateTime a, DateTime b)`
  helper (UTC-normalized `a - b` in whole days) to
  `engagement_scheduler.dart`.
- Inject `Clock? clock` into `EngagementScheduler`
  (`_clock = clock ?? SystemClock()`), as `SessionRepository` does,
  and read `now` from it in `getRevisionNudges` and
  `_backfillMissedChecks`.
- Replace both `difference(...).inDays` counts with
  `_calendarDayDiff(now, lastAttempt)` / `_calendarDayDiff(now, lastRun)`.

Add unit tests in `test/core/services/engagement_scheduler_test.dart`
(hand-written `_FixedClock implements Clock`) with a fixed clock at
2026-03-30 01:00: an attempt at 2026-03-27 23:00 is 3 calendar
days but 2 elapsed days ago → the revision nudge fires with
`daysSince = 3` and high severity at 7 calendar days; a backfill
last-run of 2026-03-28 23:00 is 2 calendar days but 1 elapsed day
→ the welcome-back nudge is persisted. These time-of-day mismatches
reproduce the same arithmetic in any test-process timezone.
