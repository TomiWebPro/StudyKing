# Heatmap golden renders on the bare scaffold with 8dp padding, not the DashboardCard it ships in

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_en_375_light.png (375px phone; reference widget golden that does render inside its production card)
Source:
- test/features/dashboard/presentation/widgets/daily_activity_heatmap_golden_test.dart (visualMatrix wrapper, `Padding(EdgeInsets.all(8))`, ~lines 38-54)
- test/features/dashboard/presentation/widgets/summary_row_golden_test.dart (visualMatrix wrapper, `DashboardCard(body: SummaryRow(...))`, ~lines 40-57)
- lib/features/dashboard/presentation/dashboard_screen.dart (DailyActivityHeatmap inside DashboardCard, ~line 318)
- lib/features/dashboard/presentation/widgets/collapsible_card.dart (DashboardCard pads its body with `ResponsiveUtils.cardPadding`, ~lines 33-38)

## Current
The heatmap golden is rendered as a bare widget on the Scaffold: pixel-sampling this run's PNGs gives a background of `#F7F9F6` (light) / `#101C1E` (dark) - the scaffold surface - and the content starts 8dp from the edge. In the app the same widget only ever appears inside `DashboardCard`, i.e. on `surfaceContainerLowest` `#FFFFFF` (light) / `surfaceContainerLow` `#172628` (dark), behind a 1dp `outlineVariant` border, with `cardPadding` of 12dp (xs) / 20dp (lg). `summary_row` already follows that composition; the heatmap does not. Every contrast and density observation taken from this golden (empty-cell and legend contrast, cell pitch, legend placement) is therefore measured against the wrong background and inset - the earlier `sk-vis-dashboard-heatmap-empty-cell-contrast` issue even had to sample the real card colour from a `dashboard_screen` golden to make its point. All 32 heatmap cells (en/es, light/dark, x1.0/x1.5/x2.0, 375/1200) inherit the mismatch.

## Proposed
Test-level change only, in `daily_activity_heatmap_golden_test.dart`: wrap the widget exactly as production does - `DashboardCard(body: DailyActivityHeatmap(...))` inside the same `SingleChildScrollView` + `ResponsiveUtils.centeredPadding` used by the summary golden - and drop the arbitrary `Padding(all: 8)`. Optionally extract one shared `visualWidgetApp` helper in `test/helpers/visual_goldens.dart` so all three widget goldens (heatmap, nav card, summary) use the same wrapper convention. Do not change the heatmap widget itself; regenerate the matrix and re-measure contrast on the card surface.

## Acceptance
- [ ] Phone 375px: heatmap PNGs show the card surface (`#FFFFFF` light / `#172628` dark), the card border and 12dp body padding instead of scaffold + 8dp
- [ ] Desktop 1200px+: same wrapper with 20dp padding; the full-year grid still fits without a scrollbar
- [ ] en/es and x1.0/x1.5/x2.0 dark/light cells regenerated; widget layout is unchanged apart from the wrapper
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
