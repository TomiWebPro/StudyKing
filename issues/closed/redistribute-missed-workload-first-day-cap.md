# `redistributeMissedWorkload` applies the first future day's per-day cap to every redistributed day
Status: claimed by opencode-agent at 2026-10-11T14:16:35Z

**Severity:** minor
**Affected area:** Planner — `lib/features/planner/services/personal_learning_plan_service.dart` (`redistributeMissedWorkload`)
**Reported by:** codebase audit

## Description

When redistributing missed study minutes, the per-day ceiling is derived from the
**first** future non-rest day only, then reused for every redistributed day:

```dart
final maxExtraPerDay = plan.dailyPlans
    .where((d) => d.date.dateOnly.isAfter(todayStart) && !d.isRestDay)
    .map((d) => (d.targetMinutes * 0.5).ceil().clamp(15, 9999))
    .firstOrNull ?? 60;                       // line 731-734 — first day's cap
final extraPerDay = baseExtraPerDay.clamp(0, maxExtraPerDay);  // line 735 — applied to ALL days
...
return day.copyWith(targetMinutes: day.targetMinutes + extraPerDay);  // same extraPerDay everywhere
```

The intent of `(d.targetMinutes * 0.5)` is "add at most half of *that day's*
target". Because the cap is taken from `.firstOrNull`, a day with a larger target
(larger allowed cap) is capped by the first day's smaller cap, so missed workload
is under-redistributed.

Counterexample: day 1 target 30 min (cap 15), day 2 target 120 min (cap 60),
`missedMinutes = 90` over 2 days → `baseExtraPerDay = 45`, `maxExtraPerDay = 15`
(from day 1) → `extraPerDay = 15` on **both** days → only 30 of the 90 missed
minutes are redistributed, even though day 2 could have absorbed up to 60.

## Steps to reproduce

1. Build a plan whose first future non-rest day has a small `targetMinutes`
   (e.g. 30) and a later non-rest day has a large `targetMinutes` (e.g. 120).
2. Call `redistributeMissedWorkload(studentId, 90, plan, strategy: 'days:2')`.

**Expected vs Actual**

- **Expected:** each day receives `min(baseExtraPerDay, half of *its own*
  target)` — day 1 +15, day 2 +45 (up to its 60 cap), redistributing 60 minutes.
- **Actual:** both days receive +15 (first day's cap), redistributing only 30
  minutes; the remaining missed workload is silently dropped.

## Code analysis

- `lib/features/planner/services/personal_learning_plan_service.dart:731-734` —
  `maxExtraPerDay` computed with `.firstOrNull` over the per-day caps.
- `lib/features/planner/services/personal_learning_plan_service.dart:735` —
  `extraPerDay = baseExtraPerDay.clamp(0, maxExtraPerDay)` freezes a single
  value for all days.
- `lib/features/planner/services/personal_learning_plan_service.dart:737-751` —
  the `.map()` applies the same `extraPerDay` to every matching day instead of
  clamping per day.
- Caller: `recordDailyAdherence` (line 614) invokes this when the student is
  behind, so the under-redistribution silently shrinks catch-up plans.

## Suggested approach

Compute the cap per day inside the `.map()` and clamp each day's addition
individually, e.g.
`targetMinutes: day.targetMinutes + baseExtraPerDay.clamp(0, (day.targetMinutes * 0.5).ceil().clamp(15, 9999))`,
and add a test with heterogeneous daily targets asserting the larger-target day
receives more than the first day's cap.
