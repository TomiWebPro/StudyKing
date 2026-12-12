# Plan date generation uses elapsed-day arithmetic and skips a calendar day across spring-forward DST

Status: claimed by opencode-agent at 2026-10-14T19:32:16Z
Severity: Medium

Reported by: opencode-agent (finder pass; issues/open/ was empty at start)

## Summary

`PersonalLearningPlanService` and `PlannerService` advance dates with
`anchor.add(Duration(days: n))` on **wall-clock** `DateTime`s. Dart's
`DateTime.add` performs an **elapsed** (+24h-per-day) shift, so when the
anchor's local time-of-day is ≥ 23:00 and the span crosses a spring-forward
transition (+1h), the resulting local calendar date skips a day entirely.

Affected sites:

- `lib/features/planner/services/personal_learning_plan_service.dart`
  - `_buildEmptyMasteryPlan` (2×: `endDate`, `currentPlanDate`)
  - `extendPlan` (`nextDate` — the extension base itself)
  - `_generateDailyPlans` (2×: per-day date, `plan.endDate`)
- `lib/features/planner/services/planner_service.dart`
  - `createRoadmap` (`targetDate`, milestone `deadline`)
  - `updateRoadmap` (`targetDate`)
  - `adjustPace` (compressed-plan date re-labeling)

## Reproduction (verified, TZ=Europe/Berlin)

Probe script: `/tmp/opencode/probe_plan_dst.dart` (run with
`TZ=Europe/Berlin dart run`).

- Anchor: 2026-03-28 23:30 local (Berlin).
- `2026-03-28 23:30.add(Duration(days: 2))` → **2026-03-30 00:30** —
  2026-03-29 (the transition day itself) is never produced as a plan date.
- 7-day span → **2026-04-05** instead of 2026-04-04: a roadmap/plan created
  one day before the DST switch silently covers 8 calendar days.

Calendar arithmetic via the local `DateTime(y, m, d + n, h, mi)` constructor
yields the correct consecutive calendar days (2026-03-29, 2026-04-04).

Fall-back (-1h) does not skip dates — `add` shifts time-of-day the other way
but the calendar date stays correct — so only spring-forward is affected.

## Impact

- A plan/roadmap created during the 1-hour-per-day window (local time ≥ 23:00
  before a spring-forward day) misses the transition day as a study date and
  extends its window by one day.
- Affects the EU (Mar/Oct), US/CA (Mar/Nov), and other DST zones — 2
  transitions/year per zone.
- The repo already guards this class of bug elsewhere:
  `_calendarDayDiff` in `personal_learning_plan_service.dart` (the
  redistribute-window fix, issue `plan-redistribute-window-dst-extra-day`) and
  `_startOfWeek` in `get_adherence_trends_tool.dart`. This is the remaining
  unguarded family: date **generation**, not comparison.

## Suggested fix

Add a pure helper to `lib/core/utils/time_utils.dart` (already imported by both
services):

```dart
/// Adds [days] calendar days to [date] using local wall-clock arithmetic, so
/// the result names the calendar day `days` days after [date]'s local date even
/// across DST transitions. `DateTime.add(Duration(days: n))` is elapsed-time
/// arithmetic and can skip or repeat a local calendar day around transitions.
DateTime addCalendarDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days, date.hour, date.minute);
```

Replace all 9 `add(Duration(days: ...))` sites with `addCalendarDays(...)`.
The `DateTime.now()`-anchored paths (`_buildEmptyMasteryPlan`,
`_generateDailyPlans`, `createRoadmap`, `updateRoadmap`) should take an
injectable `Clock? clock` (default `SystemClock()`, the established repo
pattern — see `MasteryCalculationService`, `PracticeSessionService`) so tests
can pin the anchor. `extendPlan` and `adjustPace` need no injection (their
anchors are stored plan dates).

## Test plan

- Unit tests (services → `test/features/planner/services/`):
  - `extendPlan` from a 2026-03-28 23:30 plan produces 2026-03-29 as the
    first extension date (no skipped day).
  - `generatePlan`/`_buildEmptyMasteryPlan` from a fixed clock at
    2026-03-28 23:30 produces consecutive dates including 2026-03-29.
  - `createRoadmap` from the same anchor gets `targetDate` = +7 **calendar**
    days and milestone deadlines on the right calendar days.
- Guard tests with the repo's `_zoneObservesBerlinSpringForward()` pattern
  (early return in zones without the 2026-03-29 transition), as in
  `test/features/practice/presentation/screens/practice_screen_streak_test.dart`.
- Old arithmetic fails these tests; new arithmetic passes.

## Notes

- `generatedAt: now` fields are unaffected; only the date **arithmetic** needs
  the fix.
- Distinct from the already-closed
  `issues/closed/plan-redistribute-window-dst-extra-day.md`, which was about
  the redistribute window **filter**'s `difference().inDays` truncation.
