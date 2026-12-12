# Per-subject pace slider: 0.5-hour goals silently round up to 1 hour
Status: claimed by opencode-agent at 2026-10-11T19:05:38Z

## Severity
Low-medium — the multi-subject pace sliders offer half-hour steps, but `SyllabusGoal.targetHoursPerDay` is an `int`, so every 0.5-hour setting (including the slider minimum) is rounded up to the next full hour; the slider snaps back after reload and the plan's global daily target is inflated by the rounded-up hours.

## Affected area
Planner — `lib/features/planner/services/planner_service.dart` (`updateSyllabusGoalHours`, rounding at line 855) and `lib/features/planner/presentation/widgets/pace_adjustment_card.dart` (per-subject slider at lines 134-143); model `lib/features/planner/data/models/personal_learning_plan_model.dart:132`.

## Description
The per-subject pace slider is configured with half-hour granularity:

```dart
Slider(
  value: goalHours,          // goal.targetHoursPerDay.toDouble()
  min: 0.5,
  max: 8.0,
  divisions: 15,             // (8.0 - 0.5) / 15 = 0.5-hour steps
  ...
  onChanged: (value) => _updateSyllabusHours(goal, value),
)
```

`_updateSyllabusHours` → `PlannerService.updateSyllabusGoalHours(subjectId, newHours)`, which persists the goal into an **`int`** field:

```dart
targetHoursPerDay: targetHoursPerDay.round(),   // planner_service.dart:855
```

`SyllabusGoal.targetHoursPerDay` is declared `final int targetHoursPerDay` (`personal_learning_plan_model.dart:132`), and `fromJson` casts `json['targetHoursPerDay'] as int?` (`:155`). `0.5.round() == 1` in Dart, so:

- dragging a subject's slider to the minimum 0.5 h/day persists **1** h/day;
- after `updateSyllabusGoalHours` → `adjustPace` reloads the plan, the goal reads back `1.0` and the slider snaps back from 0.5 to 1.0;
- `_applyPerSubjectPace` (`pace_adjustment_card.dart:201-212`) and the recomputed global target (`planner_service.dart:863-866`) sum the rounded-up integers, so the plan's daily minutes are inflated (e.g. a 0.5 h subject contributes 60 min instead of 30).

The slider's own label shows the dragged value (e.g. "0.5 hours/day"), so the UI state and the persisted state disagree.

## Steps to reproduce
1. Open the planner with a multi-subject plan (per-subject sliders visible).
2. Drag one subject's slider to 0.5 hours/day and release.
3. Observe: after the provider reloads the plan, the slider snaps back to 1.0 hours/day and the displayed goal is "1.0 hours/day"; the global pace is computed from 1 h, not 0.5 h.

**Expected vs Actual**

- **Expected:** a 0.5 h/day goal is persisted as 0.5 h/day (or the slider is restricted to whole-hour steps so the UI matches the model).
- **Actual:** half-hour values are rounded up to the next full hour, the slider snaps back, and the global daily target is inflated.

## Code analysis
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:134-143` — per-subject `Slider(min: 0.5, max: 8.0, divisions: 15)` → 0.5-hour steps.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:193-199` — `_updateSyllabusHours` passes the raw double to the service.
- `lib/features/planner/services/planner_service.dart:850-856` — `SyllabusGoal(..., targetHoursPerDay: targetHoursPerDay.round())` — `0.5.round() == 1`.
- `lib/features/planner/data/models/personal_learning_plan_model.dart:132` — `final int targetHoursPerDay;`.
- `lib/features/planner/data/models/personal_learning_plan_model.dart:155` — `fromJson` casts to `int?`.
- `lib/features/planner/services/planner_service.dart:863-874` — global target recomputed as the sum of the rounded integer goals, then `adjustPace`.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:201-212` — `_applyPerSubjectPace` sums `goal.targetHoursPerDay * 60`.

## Suggested approach
Either (a) widen `SyllabusGoal.targetHoursPerDay` to `double` (with JSON round-trip and Hive migration care) so half-hour goals persist exactly, or (b) keep the `int` model and restrict the slider to whole-hour steps (`min: 1`, `divisions: 7`) so the UI never offers a value the model cannot represent. Option (a) preserves the existing half-hour UX; add a widget test asserting a 0.5 h goal survives a save/reload round-trip (or, for option (b), that the slider only produces whole hours).
