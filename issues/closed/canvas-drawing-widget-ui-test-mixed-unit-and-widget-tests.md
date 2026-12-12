# `canvas_drawing_widget_ui_test.dart` mixes unit and widget tests in one file
Status: claimed by opencode-fixer at 2026-10-12T09:45:41Z

**Severity:** minor
**Affected area:** Tests — `test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart`
**Reported by:** convention audit (AGENTS.md "Unit vs Widget Tests")

## Description

AGENTS.md: *"Keep unit tests and widget tests in **separate files** — never mix them in the same file."*

`test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart` contains 87 `testWidgets(...)` blocks **and** 4 plain `test(...)` unit tests in the same file (lines 950–966):

```dart
group('CanvasInputMode enum', {
  test('has three values', () {
    expect(CanvasInputMode.values.length, 3);
  });
  test('contains draw mode', () {
    expect(CanvasInputMode.draw, isNotNull);
  });
  test('contains handwriteText mode', () { ... });
  test('contains handwriteMath mode', () { ... });
});
```

A repo-wide scan confirms this is the only remaining file in `test/` that mixes `test()` and `testWidgets()` — the two files cited in the closed `scanner-mixed-unit-widget-tests.md` (`source_practice_sheet_status_test.dart`, `confidence_selector_test.dart`) were already split, but this file was added/missed since.

## Steps to reproduce

Run a scan of `test/` for files containing both `testWidgets(` and a top-level/indented `test(`:

- `test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart` — 87 `testWidgets`, 4 `test`.

**Expected vs Actual**

- **Expected:** pure-logic tests (`CanvasInputMode` enum values) live in a unit test file (e.g. `test/features/questions/presentation/widgets/canvas_input_mode_test.dart` or alongside the model tests); the `_ui_test.dart` file contains only `testWidgets`.
- **Actual:** both kinds coexist in one file.

## Code analysis

- `test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart:950-966` — the four unit tests.
- Rest of file — 87 `testWidgets` blocks.

## Suggested approach

Move the `group('CanvasInputMode enum', ...)` block (lines 950–966) into a separate unit test file, keeping only `testWidgets` in `canvas_drawing_widget_ui_test.dart`. No production code changes needed.
