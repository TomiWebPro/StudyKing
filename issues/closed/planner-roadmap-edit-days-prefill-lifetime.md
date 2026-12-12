# Roadmap edit dialog pre-fills Days with total lifetime, not remaining days

Status: claimed by fixer-tomi-Automation-3226849 at 2026-10-14T18:47:21Z (took over from fixer-inline-Automation-3204775, stale)
## Severity

Medium — user-facing wrong value; saving silently extends the plan.

## Affected area

Planner — roadmap edit dialog
(`lib/features/planner/presentation/planner_screen.dart:66-70`)

## Description

The edit-roadmap dialog pre-fills the "Days" field with
`targetCompletionDate.difference(createdAt).inDays` — the roadmap's
total lifetime (creation → target). But `PlannerService.updateRoadmap`
re-anchors `targetCompletionDate` to the edit time
(`now.add(Duration(days: days))`, `planner_service.dart:455-456`)
while keeping the original `createdAt`. The two disagree:

- First edit of a 30-day plan that is already 10 days old: the field
  shows 30, but the plan only has 20 days left. Saving it re-anchors
  the target to now+30 and silently extends the deadline by 10 days.
- After any update, the pre-fill inflates further: a 30-day plan
  updated once at day 10 (target = day-10 + 30d) pre-fills
  (day-10+30d) - createdAt = 40 on the next edit. Saving unchanged
  stretches the plan to now+40. Each edit cycle adds the roadmap's
  age to the plan.

The "Days" field follows `updateRoadmap`'s "complete in N days from
now" semantics, so the pre-fill must be the *remaining* days until
the target, which preserves the deadline exactly when saved unchanged.

## Steps to reproduce

1. Create a roadmap with goal "Learn Spanish" and 30 days.
2. Wait 10 days (or edit the stored roadmap so `createdAt` is 10 days
   in the past and `targetCompletionDate` is 20 days in the future).
3. Open the roadmap card's menu → Edit.
4. Observe the "Days" field.

## Expected vs Actual

- Expected: Days pre-fills 20 (the remaining days). Saving with the
  pre-filled value keeps the deadline unchanged.
- Actual: Days pre-fills 30 (total lifetime). Saving silently moves
  the deadline 10 days further out. After one update the pre-fill
  inflates to 40, and each subsequent save extends the plan again.

## Code analysis

- `lib/features/planner/presentation/planner_screen.dart:69` —
  pre-fill computes `targetCompletionDate!.difference(createdAt).inDays`
  (lifetime, not remaining days).
- `lib/features/planner/services/planner_service.dart:455-456` —
  `updateRoadmap` sets `targetDate = now.add(Duration(days: days))`,
  re-anchoring the target to the edit time while `createdAt`
  (`planner_service.dart:460`, `copyWith` does not touch `createdAt`)
  stays at the original creation instant.
- `lib/features/planner/presentation/widgets/milestone_timeline.dart:117-121`
  renders the timeline from `createdAt` to `targetCompletionDate`, so
  the inflated target also stretches the displayed timeline.

## Suggested approach

Pre-fill the remaining days instead of the lifetime:

```dart
text: existing != null && existing.targetCompletionDate != null
    ? '${existing.targetCompletionDate!.difference(DateTime.now()).inDays}'
    : '30',
```

Clamp at 0 so an overdue roadmap (negative remaining) pre-fills 0
rather than a negative number. This matches `updateRoadmap`'s
re-anchoring semantics: saving with the pre-filled value preserves
the exact deadline, and editing an overdue plan re-anchors it to
now+days.
