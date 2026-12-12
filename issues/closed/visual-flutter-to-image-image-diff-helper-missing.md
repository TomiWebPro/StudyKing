# Missing image-diff helper in flutter_to_image package — no visual diff PNG for agent loop

Status: claimed by flutter-to-image-builder at 2026-10-20T04:19:35Z
## Vision ref

`docs/vision_next_term.md` §1.1:
> "Agent loop: visual diffs are attached to issues (`expected vs actual` PNG + diff) so future UI work can be judged visually."

`docs/vision_next_term.md` §1.2 (Acceptance criteria):
> "Package renders a representative screen to PNG in `flutter test` without network/GPU; unit-tested itself (sizes, locales, themes)."

`docs/development/visual-testing.md` §297–303 (CI behaviour):
> "CI runs golden tests without `--update-goldens`. A failure means a visual regression was detected — the diff image is saved to the CI artifacts for review."

## Closeness

DRIFTING — the `flutter_to_image` package provides comprehensive rendering
helpers (`renderWidgetToPng`, `renderScreenToPng`, `renderGoldenMatrixFull`,
`renderScreenGoldenTextScaleSweep`, etc.) and is unit-tested for sizes,
locales, themes, and text-scale. However, the vision explicitly calls for
**visual diffs** to be attached to issues for the agent loop and CI, and there
is **no image-comparison or diff-rendering API** in the package. The only
comparison capability is `flutter_test`'s built-in `matchesGoldenFile` /
`GoldenFileComparator.compare`, which throws on mismatch — it does not expose a
diff PNG programmatically. Agents and CI have no way to produce a
side-by-side or overlay diff image that highlights *which* pixels changed,
making it impossible to judge visual regressions at a glance.

## Severity

MINOR — the package is functional for rendering, but the agent-loop and
CI workflow described in the vision (attach diff images to issues, review
visual regressions) cannot operate without a reusable diff helper. Work
exists to add one, but has not been filed or implemented.

## Affected area

- `packages/flutter_to_image/lib/` (public API surface — no diff helper)
- `packages/flutter_to_image/test/` (no diff tests)
- `docs/development/visual-testing.md` (no diff helper documented)

## Description

The `flutter_to_image` package can render any widget to a PNG, but cannot
compare two PNGs and produce a diff. When a golden test fails, the agent
(or CI) needs a visual diff image — e.g. an overlay where differing pixels
are highlighted in red — so the regression can be judged quickly. Today the
package exposes:

- `renderWidgetToPng` / `renderWidgetToImageResult` — render a widget to PNG
- `buildGoldenPath` / `buildGoldenPathWithTextScale` — path conventions
- `renderGoldenMatrix` / `renderGoldenMatrixFull` — locale × size × theme matrices
- `renderScreenGoldenMatrixFull` / `renderScreenGoldenTextScaleSweep` — screen-level matrices

What is missing:

1. **`ImageComparisonResult`** — a data class carrying match status, pixel
   counts, percentage difference, and the diff PNG bytes.
2. **`compareImages`** — takes `expected` and `actual` PNG byte arrays,
   decodes both, compares pixel-by-pixel, and returns an
   `ImageComparisonResult` whose `diffPng` highlights differing pixels.

The existing test helpers (`dashboard_nav_card_golden_test.dart:40`,
`dashboard_screen_golden_test.dart:101`) use `goldenFileComparator.compare`,
which throws `Exception` with a numeric pixel count but does **not** produce
a diff image. The vision's "diff image saved to CI artifacts" cannot be
fulfilled without a package-level helper.

## Steps to reproduce

1. Read `packages/flutter_to_image/lib/flutter_to_image.dart` — it exports only
   `renderer.dart` and `golden_matrix.dart`.
2. Search the package for `compareImages`, `ImageComparisonResult`, or
   `diffImage` — none exist.
3. Read `packages/flutter_to_image/test/` — no test file exercises image
   comparison or diff generation.
4. Read `docs/development/visual-testing.md` — the "CI behaviour" section
   (line 297) mentions "the diff image is saved to the CI artifacts" but no
   package API is documented for producing one.

## Expected per vision vs Actual in code

- **Expected:** `packages/flutter_to_image` exports `compareImages(Uint8List
  expected, Uint8List actual, {Color highlightColor, double tolerance})`
  returning `ImageComparisonResult` with `matches`, `differingPixels`,
  `percentDifferent`, and `diffPng` (a PNG that highlights differing pixels).
  Tests verify identical images match, different images differ, diff dimensions
  match inputs, and diff PNG is valid. Docs document the API for CI / agent-loop
  use.
- **Actual:** No comparison API exists. `packages/flutter_to_image/lib/
  src/renderer.dart:58` defines `renderWidgetToPng` only. No `ImageComparisonResult`
  symbol exists anywhere in the package.

## Code analysis (file:line)

- `packages/flutter_to_image/lib/flutter_to_image.dart:11-12` — barrel file
  exports `src/renderer.dart` and `src/golden_matrix.dart`; no diff module.
- `packages/flutter_to_image/lib/src/renderer.dart:58` — defines
  `renderWidgetToPng` / `renderWidgetToImageResult`; no comparison helpers.
- `packages/flutter_to_image/lib/src/golden_matrix.dart:1` — imports
  `renderer.dart` only; no diff helpers.
- `packages/flutter_to_image/test/renderer_test.dart` — tests rendering only;
  no comparison tests.
- `packages/flutter_to_image/test/golden_matrix_test.dart` — tests matrix
  helpers only; no comparison tests.
- `test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart:40`
  — `_expectGolden` uses `goldenFileComparator.compare` (throws, no diff image).
- `docs/development/visual-testing.md:297-303` — "CI behaviour" mentions diff
  image in artifacts but no API documented.

## Solidification criteria

1. `packages/flutter_to_image` exports a new `diff.dart` module (or adds to
   `renderer.dart`) containing `ImageComparisonResult` and `compareImages`.
2. `compareImages(expected, actual, {highlightColor, tolerance})` decodes both
   PNGs via `ui.instantiateImageCodec`, compares RGBA pixels, and returns
   `ImageComparisonResult` with:
   - `matches: bool` — true if `differingPixels <= tolerance * totalPixels`
   - `differingPixels: int` — exact count of differing pixels
   - `percentDifferent: double` — percentage (0–100)
   - `diffPng: Uint8List` — PNG where matching pixels are transparent (or
     from expected) and differing pixels are highlighted
   - `width` / `height: int` — dimensions of the compared images
3. The package's test suite includes widget tests verifying: identical images
   match (diffPng is valid PNG), different images differ (differingPixels > 0),
   diff dimensions match inputs, and diff PNG has correct magic bytes.
4. `docs/development/visual-testing.md` documents `compareImages` /
   `ImageComparisonResult` under a new "Image diff helper" section, including a
   code snippet for CI / agent-loop use.
5. `docs/development/visual-testing.md` barrel file `flutter_to_image.dart`
   export list is updated.
6. `flutter analyze` in the package root is clean.
7. `flutter test` in the package root passes.
