# KPI tiles reuse the outer card's 12dp radius at a 12-20dp inset, so nested corners fan out

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-125555-c2408d63/summary_row_en_375_light.png (375px phone, light)
- build/screenshots/20261213-125555-c2408d63/summary_row_en_1200_light.png (1200px desktop, light)
- build/screenshots/20261213-125555-c2408d63/summary_row_es_375_dark.png (375px phone, es, dark)
Source:
- lib/core/widgets/gradient_container.dart (GradientContainer default `borderRadius = 12`, ~lines 6-15 and ~line 31)
- lib/core/widgets/metric_card.dart (MetricCard builds GradientContainer without a radius, ~lines 26-45)
- lib/core/theme/app_theme.dart (CardThemeData.shape uses AppRadius.circularMd, ~lines 252-263)
- lib/core/utils/responsive.dart (ResponsiveUtils.cardPadding 12/16/20/20, ~lines 133-145)
- lib/features/dashboard/presentation/widgets/summary_row.dart (MetricCard grid inside DashboardCard body, ~lines 69-128)
- lib/features/sessions/presentation/session_tracker_screen.dart (GradientContainer borderRadius: 16, ~lines 357-359)
- lib/core/constants/app_radius.dart (AppRadius.md = 12, lg = 16, ~lines 10-11)

## Current

The KPI tiles are nested inside a `DashboardCard`: the outer card has a 12dp radius (`CardTheme` -> `AppRadius.circularMd`) and every `MetricCard` inside it also draws a 12dp radius (`GradientContainer` literal) while being inset by `cardPadding`. Measured on the 2x goldens: at 375 the card border is at x=12 and the first tile border at x=24 (12dp inset); at 1200 the card starts at x=40, the first tile at x=60 (20dp inset), tiles 200dp wide with 20dp gaps.

Equal radii at an inset are not concentric: the diagonal gap between the two borders is `inset * sqrt(2)` instead of `inset`, i.e. ~41% wider at the corner than on the straight edges (~5dp extra at phone, ~8dp extra at desktop). The corner reads as "inside-out" - the classic nested-card artifact. The same shared `GradientContainer` also hardcodes 12 (MetricCard) and 16 (SessionTracker) instead of using the radius tokens, so there is no single radius contract to fix this in one place.

## Proposed

Widget-level: add a concentric-radius helper next to the tokens, e.g. `AppRadius.concentric(double outer, double inset) => BorderRadius.circular(math.max(AppRadius.xs, outer - inset))`, make `GradientContainer` default to a token instead of the literal, add a `borderRadius` parameter to `MetricCard` forwarded to `GradientContainer`, and have `SummaryRow` pass the nested radius (it is inside a padded `DashboardCard`). Replace `borderRadius: 16` in `session_tracker_screen.dart` with `AppRadius.circularLg`. Keep the gradient, border and padding as they are.

## Acceptance

- [ ] Phone 375px: each KPI tile corner radius is a token strictly smaller than the 12dp card radius (concentric or a documented step-down), while tile width (159.5dp), gap (8dp) and row heights are unchanged
- [ ] Desktop 1200px+: the same rule holds with the 20dp card padding; five tiles stay 200dp wide with 20dp gaps and the corner gap no longer exceeds the edge gap by more than ~20% (today it is ~41%)
- [ ] No raw corner-radius literals remain in GradientContainer, MetricCard or SessionTracker (all via `AppRadius`)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
