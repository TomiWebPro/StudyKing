# flutter_to_image: no screen-level text-scale sweep helper; renderScreenToPng lacks brightness

Status: claimed by flutter-to-image-builder at 2026-10-20T01:27:54Z
## Vision ref

`docs/vision_next_term.md` §1.1 — "Helpers: `renderWidgetToPng`,
`renderScreenToPng`, multi-locale matrix (`en`/`es`), light/dark,
phone/desktop widths, text-scale sweep." and §1.2 acceptance: "Package renders a
representative screen to PNG in `flutter test` … unit-tested itself (sizes,
locales, themes)."

## Closeness assessment

DRIFTING. The package ships `renderGoldenTextScaleSweep`
(`packages/flutter_to_image/lib/src/golden_matrix.dart:174`) — a **widget-level**
text-scale sweep that calls `renderWidgetToPng`. It also ships
`renderScreenGoldenMatrixFull` (`golden_matrix.dart:232`) — a **screen-level**
locale × size × theme matrix that calls `renderScreenToPng`. But there is **no**
screen-level text-scale sweep helper. Every screen golden test that needs a
text-scale sweep hand-rolls the same loop:

- `test/features/mentor/presentation/mentor_screen_golden_test.dart:157-173`
- `test/features/planner/presentation/planner_screen_golden_test.dart:187-204`
- `test/features/lessons/presentation/lesson_list_screen_golden_test.dart:239-255`
- `test/features/practice/presentation/screens/practice_screen_golden_test.dart` (text-scale sweep)
- `test/features/teaching/presentation/tutor_screen_golden_test.dart` (text-scale sweep)

Each duplicates the `for (textScale) { renderWidgetToPng(buildMaterialApp(...), ...) }`
boilerplate that should live in the package.

Additionally, `renderScreenToPng` / `renderScreenToImageResult`
(`packages/flutter_to_image/lib/src/renderer.dart:279-355`) lack the `brightness`
parameter that `renderWidgetToPng` / `renderWidgetToImageResult`
(`renderer.dart:58-69`) expose, so `ThemeMode.system` always resolves to light at
the screen level (`renderer.dart:318-320`) — an API inconsistency that prevents a
screen-level text-scale sweep from honoring system brightness.

## Severity

Medium — API gap + test-code duplication. All screen golden tests work today, but
the package's "text-scale sweep" helper cannot be used for screens (its stated
purpose), and each screen test re-implements the same loop. This stalls "continuously
develop packages/flutter_to_image" because the matrix/sweep family is incomplete at
the screen level.

## Affected area

- `packages/flutter_to_image/lib/src/golden_matrix.dart` (no screen-level text-scale sweep)
- `packages/flutter_to_image/lib/src/renderer.dart` (`renderScreenToPng`/`renderScreenToImageResult` lack `brightness`)
- `packages/flutter_to_image/test/golden_matrix_test.dart` (no screen-level text-scale sweep test)
- `packages/flutter_to_image/test/renderer_test.dart` (no `brightness` for `renderScreenToPng`)
- `packages/flutter_to_image/README.md` (docs incomplete)
- `docs/development/visual-testing.md` (API reference incomplete)

## Description

`renderGoldenTextScaleSweep` (`golden_matrix.dart:174`) iterates `textScales`
calling `renderWidgetToPng` with a single widget instance. That is correct for
widget-level rendering (bare Theme/MediaQuery/Directionality, no MaterialApp). But
screens need a `MaterialApp` ancestor (Overlay, ScaffoldMessenger, Localizations),
so `renderScreenToPng` exists for that case. There is **no** screen-level
text-scale sweep helper that calls `renderScreenToPng`.

Furthermore, `renderScreenToPng` and `renderScreenToImageResult`
(`renderer.dart:279,308`) accept no `brightness` parameter. Compare to the
widget-level functions (`renderer.dart:58,91`) which accept `Brightness? brightness`
and use it to resolve `ThemeMode.system` (`renderer.dart:135-137`). At the screen
level, `ThemeMode.system` is silently forced to light
(`renderer.dart:318-320`: `themeMode == ThemeMode.dark ? ThemeData.dark() : ThemeData.light()`).

## Steps to reproduce (student journey)

1. A builder writes a golden test for a screen whose `AppBar` has a `Tooltip` and
   wants a text-scale sweep (`1.0x`, `1.5x`, `2.0x`) to catch font-scaling
   regressions.
2. They search `packages/flutter_to_image/` for a screen-level text-scale sweep
   helper — none exists.
3. They copy the 10-line manual loop from `mentor_screen_golden_test.dart:157` —
   each of the 5 screen tests duplicates this.

## Expected per vision vs Actual in code

- **Expected:** `renderScreenGoldenTextScaleSweep` that builds a fresh
  `MaterialApp`-rooted screen per text-scale cell via `renderScreenToPng`,
  returns `Map<String, Uint8List>` keyed by `buildGoldenPathWithTextScale`.
  `renderScreenToPng` / `renderScreenToImageResult` accept `brightness` so
  `ThemeMode.system` honors system brightness, matching the widget-level API.
- **Actual:** only `renderGoldenTextScaleSweep` (widget-level); no screen-level
  sweep; `renderScreenToPng` lacks `brightness`.

## Solidification criteria

- Add `renderScreenGoldenTextScaleSweep` to
  `packages/flutter_to_image/lib/src/golden_matrix.dart`: accepts
  `screenBuilder: Widget Function(Locale, ThemeMode)` (fresh tree per cell → no
  Overlay reuse), `locales`/`size`/`textScales`/`themeModes`, delegates to
  `renderScreenToPng`, returns `Map<String, Uint8List>` keyed by
  `buildGoldenPathWithTextScale`.
- Add `brightness` param to `renderScreenToPng` / `renderScreenToImageResult`
  and mirror the widget-level `ThemeMode.system` + `brightness` resolution.
- Package-test: `renderScreenGoldenTextScaleSweep` produces one valid PNG per
  text-scale cell with distinct `buildGoldenPathWithTextScale` paths, empty for
  empty input, and renders a screen with an `AppBar` `Tooltip` (Overlay-safe via
  fresh builder per cell).
- Package-test: `renderScreenToPng` honors `brightness` for `ThemeMode.system`.
- Document `renderScreenGoldenTextScaleSweep` + `brightness` param in
  `packages/flutter_to_image/README.md` and `docs/development/visual-testing.md`.
- `flutter analyze` clean and `flutter test` passes in
  `packages/flutter_to_image/`.

Proposed exact golden matrix to add (screen-level, via the new helper):
`test/goldens/<screen>_<locale>_<width>x<textScale>_<theme>.png` for `en`/`es` ×
`375`/`1200` × `1.0`/`1.5`/`2.0` × `light`/`dark`.
