# Pace adjustment card's single-subject slider is frozen (thumb snaps back on every drag)

## Severity
Medium — the pace slider cannot be moved and "Estimated finish" never updates.

## Affected area
Planner — `lib/features/planner/presentation/widgets/pace_adjustment_card.dart` (`build`).

## Description
`_paceHours` is overwritten from the persisted plan on **every** build in the single-subject branch, with no `_initialized` guard:

```dart
if (!_initialized && state.plan != null) {          // :43 — guarded init
  _paceHours = (state.plan!.targetMinutesPerDay / 60).clamp(0.5, 8.0);
  _initialized = true;
}
...
if (!hasMultipleSubjects) {
  final currentHours = (state.plan!.targetMinutesPerDay / 60).clamp(0.5, 8.0);
  _paceHours = currentHours.toDouble();              // :56 — runs on EVERY build, unguarded
  ...
  Slider(
    value: _paceHours,
    ...
    onChanged: (value) { setState(() => _paceHours = value); },   // :96-98
  ),
}
```

The slider's `onChanged` does `setState(() => _paceHours = value)`, but the very next build re-runs line 55-56 and resets `_paceHours` from the (unchanged) persisted `targetMinutesPerDay`. The thumb therefore snaps back to the stored value on every drag — the slider is immovable, and "Estimated finish" (line 84, computed from `_paceHours`) never changes. The `_initialized` guard at line 43 exists precisely to avoid this, but the second assignment at line 56 lacks it. (The card's test only covers the null-plan path, so this is untested.)

## Steps to reproduce
1. Open the planner pace adjustment card for a plan with a single subject.
2. Drag the pace slider.

**Expected vs Actual**

- **Expected:** the thumb follows the drag, the hours label updates, and "Estimated finish" recomputes; tapping Apply persists the new pace.
- **Actual:** the thumb snaps back to the stored value on every drag; the slider is effectively frozen.

## Code analysis
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:43-46` — guarded one-time init of `_paceHours`.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:54-56` — unguarded `_paceHours = currentHours.toDouble()` on every build (the bug).
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:90-99` — `Slider(value: _paceHours, onChanged: (v) => setState(() => _paceHours = v))`.
- `lib/features/planner/presentation/widgets/pace_adjustment_card.dart:84` — "Estimated finish" derived from the (reset) `_paceHours`.

## Suggested approach
Only seed `_paceHours` once, mirroring the `_initialized` guard:
```dart
if (!hasMultipleSubjects) {
  if (!_initialized && state.plan != null) {
    _paceHours = (state.plan!.targetMinutesPerDay / 60).clamp(0.5, 8.0);
  }
  ...
}
```
(or drop the line-55-56 assignment entirely and rely on the guarded init at :43). Add a widget test that drags the slider and asserts `_paceHours` (and the rendered value) stays at the dragged value after a rebuild.
