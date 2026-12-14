# Tappable heatmap day cells have no pressed, hover or focus feedback

Status: claimed by sk-fixer-5h at 2026-12-13T23:34:44Z
Shard: widgets
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375_light.png (375px phone, ink-surface comparison)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (weeks() GestureDetector, ~lines 290-311; _swatch, ~lines 416-448)
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (InkWell, ~line 37)
- lib/core/constants/app_radius.dart (mark = 2, md = 12)

## Current
At rest the heatmap PNGs show a flat matrix of identical rounded cells; nothing marks
any cell as tappable. In the source each cell is a bare `GestureDetector` (opaque hit
test) wrapping a `Container`, so there is no ink/ripple, no hover highlight and no
pressed state - the only feedback is the 2dp selected ring and the readout text below
the legend, both of which appear after the tap is committed. The neighbouring tappable
widget in the same dashboard stack, `DashboardNavCard`, instead wraps its target in an
`InkWell` with a `AppRadius.md` ripple, so two tappable surfaces in the same card column
have different feedback anatomy. On desktop, cells only reveal themselves as
interactive through the delayed cell `Tooltip`; on phone the first tap is the only way
to discover the interaction.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`: keep the `Tooltip`, the selected
2dp ring and the aggregate `Semantics` node, but give each cell a state layer - e.g.
wrap `_swatch` in an `InkResponse` (radius `AppRadius.mark`, `containedInkWell`) or add a
`MouseRegion` + pressed overlay - using `colorScheme.onSurface` at ~8% for hover and
~12% for pressed (light), ~10%/14% (dark), clipped to the swatch. Optionally add a
`FocusableActionDetector` so keyboard focus paints the same state layer. The cell size,
week pitch and level colors must not change.

## Acceptance
- [ ] Phone 375px: pressing a cell paints a visible state layer (in addition to the selected ring); the en/es rest-state goldens are unchanged.
- [ ] Desktop 1200px+: hovering a cell highlights it and shows a click cursor; the tooltip still appears and the full year still fits.
- [ ] Dark theme: hover/pressed states use the dark color values and stay distinguishable from the level-0 fill.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
