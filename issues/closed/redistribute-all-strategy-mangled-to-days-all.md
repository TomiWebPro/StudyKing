# Catch-up "Redistribute all" strategy is mangled to 'days:all' and falls back to 3 days
Status: claimed by opencode-agent at 2026-10-13T21:53:15Z
## Severity
Medium — missed workload is redistributed over 3 days (partially dropped)
instead of all remaining days

## Affected area
`lib/features/planner/providers/planner_providers.dart:631-637`
(`catchUpWithStrategy`); consumer
`lib/features/planner/services/personal_learning_plan_service.dart:743-750`
(`redistributeMissedWorkload`)

## Description
Three UI surfaces pass the strategy string `'redistribute:all'` —
`planner_screen.dart:376`, `adherence_banner.dart:112`,
`daily_plans_section.dart:74` (the catch-up sheet's "Redistribute" button).
`catchUpWithStrategy` converts it to `strategy: 'days:$redistributeStrategy'`
= `'days:all'`. In `redistributeMissedWorkload` the `'all'` branch
(`strategy == 'all'` → all remaining days) is unreachable: `'days:all'` matches
`startsWith('days:')`, `int.tryParse('all')` returns null, and
`redistributeDays` falls back to `(3).clamp(1, plan.dailyPlans.length)`.

Concrete effect: a student who missed 3 × 60 = 180 minutes gets
`baseExtraPerDay = 60`, clamped to each day's 50% cap (30 min) — only 90 of
the 180 missed minutes are redistributed; the rest is silently dropped, and the
next 3 days are overloaded instead of spreading the load over all remaining days.

The mentor `modify_plan` tool maps `'all_remaining'` → `'all'` correctly, so the
service-level `'all'` strategy works — only the provider-level string mangling
breaks it.

## Steps to reproduce
1. Miss several days of study (daily plans uncompleted).
2. Open the catch-up sheet and choose "Redistribute" (all remaining days).

**Expected vs Actual**

- **Expected:** `redistributeMissedWorkload` receives `strategy: 'all'` and
  spreads the missed workload across all remaining days.
- **Actual:** receives `strategy: 'days:all'` → 3-day redistribution with
  dropped minutes.

## Code analysis
- `lib/features/planner/providers/planner_providers.dart:636` —
  `strategy: 'days:$redistributeStrategy'` mangles `'all'`.
- `lib/features/planner/services/personal_learning_plan_service.dart:743-750` —
  `'days:all'` parsed as `days:<int>`, `tryParse('all')` → null → 3.

## Suggested approach
Special-case the `'all'` strategy in `catchUpWithStrategy` (pass
`strategy: 'all'` when `redistributeStrategy == 'all'`, otherwise
`'days:$redistributeStrategy'`), or make `redistributeMissedWorkload` treat
`'days:all'` as the all-days strategy.
