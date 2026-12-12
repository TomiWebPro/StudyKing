# flutter_to_image has no screen-level golden matrix helper; 5 screen tests hand-roll MaterialApp loops and the package's textDirection (RTL) is untested

Status: claimed by sk-builder at 2026-10-19T22:37:13Z
## Vision ref

`docs/vision_next_term.md` §1.1 — "Helpers: `renderWidgetToPng`,
`renderScreenToPng`, multi-locale matrix (`en`/`es`), light/dark,
phone/desktop widths, text-scale sweep." and §1.2 acceptance: "Package
renders a representative screen to PNG in `flutter test` … unit-tested
itself (sizes, locales, themes)."

## Closeness assessment

DRIFTING. The package grew a screen-level `renderScreenToPng`
(`packages/flutter_to_image/lib/src/renderer.dart:279`) that wraps a screen
in `MaterialApp`, but there is **no screen-level full matrix helper**. Only
`renderGoldenMatrixFull` (`packages/flutter_to_image/lib/src/golden_matrix.dart:72`)
exists, and it reuses a *single* widget instance across all locale × size ×
theme cells via `renderWidgetToPng`. That is fine for plain widgets but
**broken for `MaterialApp`-rooted screens**: the `OverlayEntry` created by a
`Tooltip`/`PopupMenuButton` in the screen's `AppBar` is reused across cells,
raising "entry already present in a different Overlay" — exactly the trap the
screen tests work around. So every top-level screen golden test re-implements
its own 8-cell matrix loop. The package therefore fails its own acceptance
criterion that the matrix helpers work for screens, and the duplication is a
maintenance hazard that blocks "continuously develop packages/flutter_to_image."

Compounding this, `renderWidgetToPng`/`renderWidgetToImageResult` expose a
`textDirection` parameter (`packages/flutter_to_image/lib/src/renderer.dart:68,101`)
that the main-repo RTL golden (`dashboard_nav_card_golden_test.dart:150,160`)
relies on, yet the package's own test suite (`packages/flutter_to_image/test/`)
never exercises `textDirection` — an RTL regression would ship undetected.

## Severity

Medium — no broken user journeys today (the hand-rolled loops work), but the
package's headline "multi-locale matrix" helper can't be used for the very
screens it exists to support, and RTL is untested at the package level. This
directly stalls the §1 goal of letting agents "see the UI" across the locale ×
width × theme × RTL surface.

## Affected area

- `packages/flutter_to_image/lib/src/golden_matrix.dart` (no screen-level matrix helper)
- `packages/flutter_to_image/test/renderer_test.dart` (no `textDirection`/RTL case)
- `packages/flutter_to_image/test/golden_matrix_test.dart` (no screen-matrix case)
- `docs/development/visual-testing.md` (API reference + coverage table incomplete)

## Description

`renderGoldenMatrixFull` iterates `locales × sizes × themeModes` calling
`renderWidgetToPng` with the **same** `widget` object each time. For a plain
widget this is fine; for a `MaterialApp`-rooted screen it re-uses the screen's
internal `Overlay` across cells, crashing the second cell that mounts an
`AppBar` `Tooltip`/`PopupMenuButton`. The screen tests know this and instead
loop manually, building a fresh `MaterialApp` per cell:

- `test/features/dashboard/presentation/dashboard_screen_golden_test.dart:593-634`
  (en/es × 375/1200 × light/dark loop)
- `test/features/teaching/presentation/tutor_screen_golden_test.dart:390-409`
  (explicit comment: "loop manually instead of using `renderGoldenMatrixFull`")
- `test/features/mentor/presentation/mentor_screen_golden_test.dart` (same pattern)
- `test/features/lessons/presentation/lesson_list_screen_golden_test.dart:143`
- `test/features/practice/presentation/practice_screen_golden_test.dart`

`docs/development/visual-testing.md:250-288` documents the workaround but offers
no package helper to remove it.

## Steps to reproduce (student journey)

1. A builder wants a golden matrix for a screen whose `AppBar` has a `Tooltip`
   (e.g. `TutorScreen`, `MentorScreen`).
2. They try `renderGoldenMatrixFull(myScreen, ...)` — see "Overlay
   entry already present in a different Overlay" on the second cell.
3. They must copy the 20-line manual `MaterialApp` + `renderWidgetToPng` loop
   that already exists in `dashboard_screen_golden_test.dart:593`.

## Expected per vision vs Actual in code

- Expected: a `renderScreenGoldenMatrixFull` helper that renders a *screen*
  across the full locale × width × theme matrix, building a fresh `MaterialApp`
  per cell so `Overlay` entries never collide.
- Actual: only `renderGoldenMatrixFull` (widget-level, single reused widget);
  no screen-level equivalent; RTL/`textDirection` untested in the package suite.

## Code analysis (file:line)

- `packages/flutter_to_image/lib/src/golden_matrix.dart:72-105` —
  `renderGoldenMatrixFull` delegates to `renderGoldenMatrix` →
  `renderWidgetToPng(widget, ...)` with one reused `widget`; no screen variant.
- `packages/flutter_to_image/lib/src/renderer.dart:279-355` —
  `renderScreenToPng`/`renderScreenToImageResult` wrap `home` in `MaterialApp`
  but accept no matrix and no `textDirection`.
- `packages/flutter_to_image/lib/src/renderer.dart:68,101,169` —
  `textDirection` param + `Directionality` wrap exist for the widget helper but
  are never asserted by `packages/flutter_to_image/test/`.
- `packages/flutter_to_image/test/renderer_test.dart` — no `rtl`/`TextDirection.rtl`
  test; `packages/flutter_to_image/test/golden_matrix_test.dart` — no screen-matrix
  test.

## Solidification criteria

- Add `renderScreenGoldenMatrixFull` to `packages/flutter_to_image/lib/src/golden_matrix.dart`:
  takes a `screenBuilder: Widget Function(Locale, ThemeMode)` (fresh tree per
  cell → no Overlay reuse), renders the 8-cell matrix via `renderScreenToPng`,
  returns `Map<String, Uint8List>` keyed by `buildGoldenPath`.
- Package-test it on a screen whose `AppBar` has a `Tooltip` (the exact
  Overlay-reuse scenario), asserting all 8 cells render valid non-empty PNGs
  with distinct, correctly-formed paths.
- Close the package `textDirection`/RTL gap: add unit tests asserting RTL
  rendering produces valid PNG bytes and differs from LTR, and that
  `ImageResult.textDirection` is reflected.
- Document `renderScreenGoldenMatrixFull` in `docs/development/visual-testing.md`
  API reference and add `dashboard_screen` + `tutor_screen` to the coverage table.

Proposed exact golden matrix to add (screen-level, via the new helper):
`test/goldens/<screen>_<locale>_<width>_<theme>.png` for `en`/`es` ×
`375`/`1200` × `light`/`dark`.
