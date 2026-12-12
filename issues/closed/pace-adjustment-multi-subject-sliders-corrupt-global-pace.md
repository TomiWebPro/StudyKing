# Multi-subject pace sliders corrupt the global pace (and Apply uses the average instead of the sum)

## Severity
Medium — per-subject sliders are non-functional, overwrite the plan's global daily target with a single subject's hours, and the Apply button sets the global target to the average instead of the total.

## Affected area
Planner — `lib/features/planner/presentation/widgets/pace_adjustment_card.dart` (multi-subject branch, `_updateSyllabusHours`, `_applyPerSubjectPace`)

## Description
The multi-subject branch renders one slider per `SyllabusGoal` showing `goal.targetHoursPerDay` (`:108-147`), but the sliders' `onChanged` calls `_updateSyllabusHours`, which writes the dragged value to the plan's **global** `targetMinutesPerDay` via `adjustPace` — it never updates the goal the slider belongs to:

```dart
void _updateSyllabusHours(SyllabusGoal goal, double newHours) {
  ref.read(plannerProvider.notifier).adjustPace(
    (newHours * 60).toDouble(),      // :194-195 — global target, goal ignored
    AppLocalizations.of(context)!,
  );
}
```

`PlannerService.adjustPace` (`lib/features/planner/services/planner_service.dart:752-823`) sets `plan.targetMinutesPerDay = newTargetMinutesPerDay` (`:812`) and rescales **every** daily plan by the ratio (`:800-817`). So dragging "Math" from 2 h to 4 h on a 3 h/day plan rewrites the global target to 240 min and rescales all daily plans by 240/180 — while `goal.targetHoursPerDay` stays 2.0, so on the next rebuild the slider snaps back to 2 h (the per-subject edit is lost). The `goal` parameter is unused.

The Apply button is also wrong:

```dart
void _applyPerSubjectPace(PlannerState state, AppLocalizations l10n) {
  final newTotalMinutes = state.plan!.syllabusGoals.fold<int>(
    0, (sum, goal) => sum + (goal.targetHoursPerDay * 60));   // :201-206 — correct total
  final avgMinutes = state.plan!.syllabusGoals.isNotEmpty
      ? newTotalMinutes / state.plan!.syllabusGoals.length      // :207-209 — divided by count!
      : state.plan!.targetMinutesPerDay;
  ref.read(plannerProvider.notifier).adjustPace(avgMinutes, l10n);  // :210
}
```

`newTotalMinutes` is already the sum; dividing by the goal count makes the global target the **average** per-subject hours. The plan-creation convention is the **sum**: `planner_service.dart:326` (`overallHours = combinedGoals.fold(0, (sum, g) => sum + g.targetHoursPerDay)`) and `study_plan_tab.dart:129` do the same. Example: two subjects at 2 h each → Apply sets the global pace to 2 h/day instead of 4 h/day, and every daily plan is rescaled down by 2/4.

This is distinct from the open `pace-adjustment-card-slider-frozen-on-drag.md`, which covers only the single-subject branch (`:54-56` unguarded `_paceHours` overwrite).

## Steps to reproduce
1. Create a plan with two or more subjects (e.g. Math 2 h/day, Physics 1 h/day → global target 180 min/day).
2. Open the pace adjustment card (multi-subject branch) and drag the Math slider to 4 h.
3. Observe: the global daily target and all daily-plan targets are rescaled to 240 min (ratio 240/180); the Math slider snaps back to 2 h on rebuild.
4. Tap Apply: the global target becomes the average (e.g. (2+1)/2 = 1.5 h = 90 min) instead of the sum (3 h = 180 min).

**Expected vs Actual**

- **Expected:** dragging a subject's slider updates that subject's `targetHoursPerDay` (and the global target becomes the sum of per-subject hours); Apply persists the sum.
- **Actual:** dragging a slider overwrites the global pace with that one subject's hours and never updates the goal (slider snaps back); Apply sets the global pace to the average.

## Code analysis
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:108-147` — per-subject sliders (`value: goal.targetHoursPerDay`).
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:140-142` — `onChanged: (value) => _updateSyllabusHours(goal, value)`.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:193-198` — `_updateSyllabusHours` calls global `adjustPace`; `goal` is never used.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:200-211` — `_applyPerSubjectPace` divides the sum by the goal count (average) before `adjustPace`.
- `lib/features/planner/services/planner_service.dart:752-823` — `adjustPace` overwrites `targetMinutesPerDay` (`:812`) and rescales all daily plans (`:800-817`).
- `lib/features/planner/services/planner_service.dart:326` and `lib/features/planner/presentation/widgets/study_plan_tab.dart:129` — creation-time convention: global hours = **sum** of per-subject `targetHoursPerDay`.
- `lib/features/planner/data/models/personal_learning_plan_model.dart:132` — `SyllabusGoal.targetHoursPerDay` (persisted per subject).

## Suggested approach
Add a planner-service/notifier method that updates a single `SyllabusGoal.targetHoursPerDay` (and then recomputes the global target as the sum of all goals, consistent with `planner_service.dart:326`); `_updateSyllabusHours` should call it instead of `adjustPace`. `_applyPerSubjectPace` should call `adjustPace(newTotalMinutes)` (the sum it already computes) instead of `avgMinutes`. Add provider/widget tests: drag a per-subject slider and assert the goal's `targetHoursPerDay` changed, the global target equals the sum of goals, and daily plans were rescaled accordingly.
