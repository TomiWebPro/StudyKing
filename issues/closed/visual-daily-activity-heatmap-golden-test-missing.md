# DailyActivityHeatmap widget has no golden / visual test

Status: claimed by tomi at 2026-10-25T08:19:00Z
## Severity

Low — new-testing-infra / test-coverage gap. The widget has thorough structural
widget tests (`test/features/dashboard/presentation/widgets/daily_activity_heatmap_test.dart`)
but never renders a PNG so agents/tests can judge visual quality (overflow, contrast,
density, locale-specific labels, green-score gradient).

## Vision ref

`docs/vision_next_term.md` §1: "a small, continuously-developed Dart/Flutter package
that renders any StudyKing UI element to an image (PNG) headlessly, so tests and agents
can *see* the UI and optimise it."

`docs/vision_next_term.md` §1.1 acceptance: "At least one golden/visual test per
top-level screen (dashboard, …)" — the DashboardScreen already has one, but this
prominent card on the dashboard body is untested visually.

`docs/vision_next_term.md` §1.1: "Helpers: `renderScreenToPng`, multi-locale matrix
(`en`/`es`), light/dark, phone/desktop widths, text-scale sweep."

## Closeness assessment

DRIFTING — `packages/flutter_to_image` is fully implemented (render, golden matrix, diff,
save helpers). Several dashboard widgets have golden tests (DashboardNavCard, SummaryRow,
DashboardScreen itself), but `DailyActivityHeatmap` — one of the most visually distinctive
dashboard cards — has zero golden coverage. Its Spanish weekday labels ('L', 'X', 'V'),
green-gradient score cells, tooltips, semantics labels, and legend squares all render
without ever being captured as pixels. Agents cannot verify that RTL rendering or
text-scale expansion break the heatmap grid.

## Affected area

`lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart` (lines 1–327)
— `DailyActivityHeatmap`, a pure `StatelessWidget` consuming `List<DailyTrendEntry>`
with no Hive dependencies. Its existing tests at
`test/features/dashboard/presentation/widgets/daily_activity_heatmap_test.dart` only
assert structural presence (`findsOneWidget`, semantic labels) but no golden comparison.

No `test/goldens/` golden files exist for this widget.

## Description

`DailyActivityHeatmap` renders a GitHub-style activity heatmap grid with colour-coded
score cells, locale-dependent day-of-week labels (English 'M/W/F' vs Spanish 'L/X/V'),
month labels, tooltips, semantics labels, and a legend row. It is visible on every user's
dashboard but currently has no golden test — meaning visual regressions (color order swap,
overflow at large text scale, missing cells after layout change) go undetected.

## Steps to reproduce via student journey

1. Open the app on the Dashboard screen in English (light theme, phone width).
2. Observe the "Daily Activity" heat map card showing a grid of green-coloured cells
   for days the student studied.
3. Change locale to Spanish. The day labels should shift from M/W/F to L/X/V.
4. Observe: there is no golden baseline to verify these locale-specific labels render
   correctly or that the grid stays within bounds at larger text scales.

## Expected per vision vs Actual

- **Expected:** Golden PNGs under `test/goldens/` for a matrix of locale × theme
  (light/dark) × size (phone 375 × desktop 1200); a widget test uses
  `flutter_to_image.renderWidgetToPng()` to render the heatmap, calls
  `matchesGoldenFile()` for pixel comparison, and generates the golden when
  `--update-goldens` is passed.
- **Actual:** No golden images exist; the heatmap renders but no one judges its pixels.

## Code analysis

- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:19-12` —
  widget takes `dailyTrend` and `now`, no Hive.
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:104-112` —
  locale-dependent day labels use `l10n.localeName == 'es'` branch.
- `lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart:29-35` —
  `_colorForScore` maps composite score to green palette.
- `test/features/dashboard/presentation/widgets/daily_activity_heatmap_test.dart` —
  structural tests only (findsOneWidget, semantic labels, position assertions).

## Solidification criteria

- One golden test file at
  `test/features/dashboard/presentation/widgets/daily_activity_heatmap_golden_test.dart`.
- Matrix covers: locales `[en, es]` × sizes `[Size(375, 400)]` × themes `[ThemeMode.light]`
  (the widget is always rendered inside the dashboard's dark/light theme context).
- Uses `flutter_to_image.renderWidgetToPng()` with `AppLocalizations.localizationsDelegates`
  + `supportedLocales` for proper locale rendering.
- Test uses `pumpAndSettle()` and asserts `matchesGoldenFile()` against the saved PNGs.
- Goldens live under `test/goldens/daily_activity_heatmap_en_375_light.png` etc.
