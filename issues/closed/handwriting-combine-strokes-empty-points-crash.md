# combineStrokes crashes with StateError on a zero-point stroke

Status: claimed by studyking-fixer at 2026-10-14T02:50:12Z
**Severity:** minor (latent crash in a public API — no production
caller today, but the service is provided app-wide via
`service_providers.dart`)
**Affected area:** Core services —
`lib/core/services/handwriting_recognition_service.dart`
(`combineStrokes`)
**Reported by:** inline finder pass (sk-finder rules)

## Description

```dart
List<Stroke> combineStrokes(List<Stroke> strokes) {
  ...
  for (final stroke in strokes) {
    ...
    } else {
      final lastPoint = current.points.last.point;   // line 242
      final firstPoint = stroke.points.first.point;  // line 243
```

A `Stroke(points: [])` is constructible (`points` is a required
but unvalidated list), and `combineStrokes` is public. When any
non-first stroke (or the stroke that becomes `current` followed by
any other stroke) has zero points, `List.first`/`List.last` throw
`StateError: Bad state: No element`.

The rest of the same class explicitly tolerates short strokes:
`_recognizeText`, `_recognizeMath` and `_recognizeMathToken` all
skip strokes with `stroke.points.length < 2`, so the class's own
contract is that 0- and 1-point strokes are legal inputs.
`combineStrokes` is the only method that assumes ≥1 point.

## Steps to reproduce

1. Build `strokes = [Stroke(points: [DrawingPoint(point: Offset(0,0))]), Stroke(points: [])]`.
2. Call `service.combineStrokes(strokes)`.

**Expected:** the empty stroke is skipped (or merged as a no-op);
no exception.
**Actual:** `StateError: Bad state: No element` propagates to the
caller.

## Code analysis

- `lib/core/services/handwriting_recognition_service.dart:242-243`
  — unguarded `.last` / `.first` on `points`.
- `lib/core/services/handwriting_recognition_service.dart:71,96,167`
  — sibling methods guard `points.length < 2`, establishing that
  0-point strokes are valid inputs.
- `test/core/services/handwriting_recognition_service_test.dart`
  — existing `combineStrokes` tests only use 2-point strokes, so
  the crash is invisible to the suite.

## Suggested approach

Skip strokes with `points.isEmpty` at the top of the loop (and
guard the `current` merge path), matching the `< 2` guards used by
the recognition methods. Add regression tests: empty stroke in the
middle, empty first stroke, and all-empty input.
