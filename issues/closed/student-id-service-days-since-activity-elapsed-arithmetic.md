# StudentIdService.getDaysSinceLastActivity counts elapsed 24h periods, not calendar days — absence gates fire a day late across DST

Status: claimed by opencode-agent at 2026-10-14T14:53:12Z
**Severity:** Medium — user-facing absence detection is wrong
around DST transitions: the dashboard absence banner
(`>= 1`), the adherence absence deviation (`>= 3`), the
plan auto-extension dialog (`< 7` gate), and the
missed-workload redistribution window all undercount the
absence by one day whenever a spring-forward falls inside
the window, so every gate fires up to a full day late and
the dashboard shows "2 days" for a 3-calendar-day absence.

**Affected area:** Core —
`lib/core/services/student_id_service.dart`
(`getDaysSinceLastActivity`).

## Description

`getDaysSinceLastActivity()` computes
`DateTime.now().difference(last).inDays` — an
**elapsed-time** truncation on raw timestamps. Any
23h/25h calendar day (DST transition) shifts the
truncated count:

- **Spring-forward** (23h day): a Fri 23:00 → Mon 01:00
  gap (Europe/Berlin, transition 2026-03-29) spans 49h,
  so `inDays == 2` although **3 calendar days** passed.
- **Fall-back** (25h day): the same time-of-day mismatch
  (23:00 → 01:00) yields 51h → `inDays == 2` as well.

The count feeds five call sites, all of which treat it as
a calendar-day count:

1. `lib/features/dashboard/presentation/dashboard_screen.dart:175`
   — `AbsenceBanner` shown only when `daysSinceLastActivity >= 1`;
   a 1-calendar-day gap after a spring-forward computes as 0
   and the banner is suppressed.
2. `lib/core/services/plan_adherence_orchestrator.dart:81`
   — `checkAdherence` raises the absence deviation only at
   `>= 3`; a 3-calendar-day absence computes as 2 and the
   deviation (and its mentor-facing message) is a day late.
3. `lib/main.dart:567` — `_checkPlanAutoExtension` returns
   early when `< 7`; the extend-plan dialog is a day late.
4. `lib/features/planner/services/personal_learning_plan_service.dart:763`
   — `redistributeMissedWorkload` widens the redistribution
   window to the absence length; an undercounted window
   spreads the missed minutes over fewer days (more load per
   day).
5. `lib/features/mentor/services/mentor_context_builder.dart:66`
   — the LLM mentor prompt reports the wrong absence length.

Same bug class as the fixed
`lib/core/services/engagement_scheduler.dart` day counts
(commit 23fb758, issue
`engagement-scheduler-nudge-day-counts-elapsed-arithmetic`):
that fix moved to a UTC-normalized calendar-day diff and a
`Clock` injection; `StudentIdService` is the remaining site
still using elapsed-time arithmetic.

## Steps to reproduce

1. Set the device timezone to a DST-observing zone
   (e.g. Europe/Berlin).
2. Record activity (app start) on Fri 2026-03-27 23:00.
3. Open the app on Mon 2026-03-30 01:00 (after the
   2026-03-29 spring-forward).
4. Observe the dashboard absence banner / adherence
   deviation / mentor context.

**Expected vs Actual**

- **Expected:** `daysSinceLastActivity == 3` (calendar
  days); absence deviation raised at `>= 3`, banner at
  `>= 1`.
- **Actual:** `daysSinceLastActivity == 2` (49h elapsed);
  the `>= 3` deviation and the `< 7` extension dialog fire
  a full day late; the banner hides for a 1-day gap.

Verified by executing the arithmetic under
`TZ=Europe/Berlin`:
`elapsed inDays=2 (49h), calendar days=3`.

## Code analysis

- `lib/core/services/student_id_service.dart:70` —
  `DateTime.now().difference(last).inDays` (elapsed-time
  truncation on the stored `lastActivityAt` timestamp).
- `lib/core/services/student_id_service.dart:57` —
  `updateLastActivity` captures the elapsed count before
  persisting the new timestamp, so the wrong value is also
  cached for the whole app run.
- The class reads `DateTime.now()` directly, so the clock
  cannot be fixed in tests — `EngagementScheduler` already
  uses the `Clock`/`SystemClock` injection pattern
  (`lib/core/utils/clock.dart`) for the same reason.
- Established fix pattern: `_calendarDayDiff` via
  `DateTime.utc(y, m, d)` normalization in
  `lib/features/planner/providers/adherence_providers.dart:13-17`,
  `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:10-16`,
  and `lib/core/services/engagement_scheduler.dart`.

## Suggested approach

- Add a top-level (or private) `_calendarDayDiff(DateTime a, DateTime b)`
  helper (UTC-normalized `a - b` in whole days) to
  `student_id_service.dart`.
- Inject `Clock? clock` into `StudentIdService`
  (`_clock = clock ?? SystemClock()`), as `EngagementScheduler`
  does, and read `now` from it in `getDaysSinceLastActivity`
  and `updateLastActivity`.
- Replace the `difference(...).inDays` count with
  `_calendarDayDiff(now, last)`.

Add unit tests in `test/core/services/student_id_service_test.dart`
(hand-written `_FixedClock implements Clock`, mirroring
`test/core/services/engagement_scheduler_test.dart`) with a
fixed clock at 2026-03-30 01:00: a stored `lastActivityAt`
of 2026-03-27 23:00 is 3 calendar days but 2 elapsed days
ago → `getDaysSinceLastActivity()` returns 3; a fall-back
boundary (2026-10-24 23:00 → 2026-10-27 01:00) also
returns 3; same-calendar-day returns 0; no stored activity
returns -1. These time-of-day mismatches reproduce the same
arithmetic in any test-process timezone.
