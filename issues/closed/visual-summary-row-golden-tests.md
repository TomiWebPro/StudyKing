# Add golden/visual tests for SummaryRow covering en/es locales, phone/desktop widths, light/dark

Status: claimed by flutter-to-image-builder at 2026-10-16T22:20:07Z (took over from opencode-agent, stale)
## Severity

Low — new-testing-infra / test-coverage gap. No production bug, but the widget's
existing tests in `test/features/dashboard/presentation/widgets/summary_row_test.dart`
only assert widget presence (`findsOneWidget`, `findsOneWidget`) and never verify
the rendered pixels. Agents cannot see or optimise this widget's layout, contrast,
density, stale-l10n, responsive Wrap behaviour, or locale-aware number formatting.

## Affected area

`lib/features/dashboard/presentation/widgets/summary_row.dart` (lines 9–110) —
`SummaryRow`, a pure `StatelessWidget` that renders a responsive `Wrap` of
`MetricCard` widgets with locale-aware number formatting via
`formatPercent`, `formatDecimal`, and `formatCompactNumber`. No Hive or Riverpod
dependencies; takes `OverallStats` as a plain parameter.

## Description

`SummaryRow` renders five metric cards (accuracy, study time, daily activity,
topics studied, total questions) in a `Wrap` whose cross-axis count depends on
`ResponsiveUtils.breakpointOf(context)` (lines 43–53). Each metric value is
formatted with locale-aware helpers from `lib/core/utils/number_format_utils.dart`
(`formatPercent`, `formatDecimal`, `formatCompactNumber`).

Its existing tests assert structural facts (`find.text('85.0%')`,
`find.byIcon(Icons.check_circle)`) but never capture pixels. No golden/visual
test coverage exists for this widget. Agents cannot see or optimise:
- Number formatting differences between en (`85.0%`) and es locales.
- Wrap layout reflow at phone (375px) vs desktop (1200px) widths.
- Light vs dark theme contrast on `MetricCard` gradient containers.
- Stale-l10n if locale switching does not rebuild the widget.

## Steps to reproduce

1. Render `SummaryRow` with sample `OverallStats` at phone width (375px) in
   Spanish with LTR text direction using `flutter_to_image` `renderWidgetToPng`.
2. Observe: no golden image exists to catch visual regressions across locale,
   width, or theme.

## Expected vs Actual

- Expected: golden PNGs under `test/goldens/` for a matrix of
  locale × width × theme; a test using `flutter_to_image`
  `renderWidgetToPng` renders the widget and `matchesGoldenFile` asserts pixels.
- Actual: no visual test coverage; only structural widget assertions.

## Code analysis

- `lib/features/dashboard/presentation/widgets/summary_row.dart:9-110`
  — widget under test. Responsive Wrap at lines 43-65; locale-aware formatting
  at lines 61, 71, 82, 98.
- `lib/core/widgets/metric_card.dart:5-58` — nested child widget using
  `GradientContainer` and responsive padding.
- `lib/core/utils/number_format_utils.dart` — locale-aware formatting helpers.
- `test/features/dashboard/presentation/widgets/summary_row_test.dart`
  — existing widget tests only assert `findsOneWidget` (lines 19-139).
- `packages/flutter_to_image/` — package skeleton exists (renderer.dart,
  golden_matrix.dart) but is not yet a dependency in root `pubspec.yaml`.
- No `test/goldens/` directory exists yet.

## Suggested approach

1. Add `flutter_to_image` as a path dependency in root `pubspec.yaml`.
2. Add `packages/flutter_to_image/test/golden_matrix_test.dart` unit test for
  `renderGoldenMatrix` and `buildGoldenPath`.
3. Add `test/features/dashboard/presentation/widgets/summary_row_golden_test.dart`
  using `flutter_to_image` `renderWidgetToPng` to render `SummaryRow` across the
  matrix:
  - Locales: `en`, `es` (using `AppLocalizations.localizationsDelegates`)
  - Widths: 375 (phone), 1200 (desktop)
  - Themes: light, dark
  - Path convention: `test/goldens/summary_row_${locale}_${width}_${theme}.png`
  - 8 golden PNGs total (2 locales × 2 widths × 2 themes).
4. Document API and workflow in `docs/development/visual-testing.md`.
5. Ensure `flutter analyze` passes and `flutter test` on touched files passes.
