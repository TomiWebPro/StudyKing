# Add golden/visual tests for DashboardNavCard covering en/es locales, phone/desktop widths, light/dark, and RTL

Status: claimed by builder-user at 2026-10-18T10:17:26Z (took over from builder-user, stale)
## Severity

Low — new-testing-infra / test-coverage gap. No production bug, but the widget's
existing tests only assert `findsOneWidget` and never judge visual quality
(overflow, contrast, density, stale-l10n, chevron direction in RTL).

## Affected area

`lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart` (lines 3–62)
— `DashboardNavCard`, a pure `StatelessWidget` with no Hive dependencies.

## Description

`DashboardNavCard` renders a tappable card with an icon, title, subtitle, and a
chevron that flips direction based on `Directionality.of(context)` (lines 49–51).
Its existing tests in `test/features/dashboard/presentation/widgets/dashboard_nav_card_test.dart`
only assert widget presence (`findsOneWidget`); they never verify the rendered
pixels. Agents cannot see or optimise this widget's layout, contrast, or RTL
behaviour.

The repo now needs a `packages/flutter_to_image/` skeleton (per `vision_next_term.md`
§1) that renders any widget to PNG headlessly under `flutter test`. This issue asks
for that package + the first golden matrix for `DashboardNavCard`.

## Steps to reproduce

1. Render `DashboardNavCard` at phone width (375px) in Spanish with LTR text
   direction.
2. Observe: no golden image exists to catch visual regressions.

## Expected vs Actual

- Expected: golden PNGs under `test/goldens/` for a matrix of
  locale × width × theme; a test using `flutter_to_image`
  `renderWidgetToPng` renders the widget and `matchesGoldenFile` asserts pixels.
- Actual: no visual test coverage; only structural widget assertions.

## Code analysis

- `lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart:3-62`
  — widget under test. RTL-aware chevron at line 49:
  `Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right`.
- `test/features/dashboard/presentation/widgets/dashboard_nav_card_test.dart`
  — existing widget tests only assert `findsOneWidget` (lines 13–88).
- No `packages/flutter_to_image/` directory exists yet.
- No `test/goldens/` directory exists yet.

## Suggested approach

1. Create `packages/flutter_to_image/` package with
   `renderWidgetToPng(Widget, {size, pixelRatio, locale, themeMode, textScale,
   localizationsDelegates, supportedLocales})` → `Uint8List` PNG, using
   `TestWidgetsFlutterBinding.ensureInitialized()` + `RenderRepaintBoundary.toImage()`.
2. Add the package as a path dependency in the root `pubspec.yaml`.
3. Unit-test the package itself under `packages/flutter_to_image/test/`.
4. Add `test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart`
   using `flutter_to_image` to render `DashboardNavCard` across the matrix:
   - Locales: `en`, `es`
   - Widths: 375 (phone), 1200 (desktop)
   - Themes: light, dark
   (4 golden files per locale × width × theme = 8 PNGs; path convention
   `test/goldens/dashboard_nav_card_${locale}_${width}_${theme}.png`.)
5. Document API and workflow in `docs/development/visual-testing.md`.
6. Ensure `flutter analyze` passes and `flutter test` on touched files passes.
