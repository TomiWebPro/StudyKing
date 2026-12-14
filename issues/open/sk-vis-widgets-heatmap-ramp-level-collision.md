# Heatmap activity ramp repeats its own colours: levels 1/3 and 2/4 are the same luminance

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_375_light.png (375px phone, light)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_1200_light.png (1200px desktop, light)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_es_375_light.png (375px phone, es)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_lightLevels/_darkLevels, ~lines 48-61)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_swatch inner bar, ~lines 416-448)

## Current

The five-step ramp was built to alternate luminance so *adjacent* steps stay above 3:1, but it never checks non-adjacent steps, so the ramp repeats itself. Sampled from the current goldens (the palette literals are present verbatim in the PNGs):

- Light: L0 `#CDCDCD`, L1 `#388051`, L2 `#062015`, L3 `#24836F`, L4 `#00192B` - L1 vs L3 = **1.04:1**, L2 vs L4 = **1.04:1**.
- Dark: L0 `#2C2C2C`, L1 `#389259`, L2 `#E0FFEB`, L3 `#258F91`, L4 `#F0FDFF` - L1 vs L3 = **1.00:1**, L2 vs L4 = **1.03:1**.
- Adjacent pairs are fine (3.0-3.9:1), so the defect is only in the non-adjacent pairs.

A week with a 2/4 score and a week with a 4/4 score therefore get the same colour, and the same holds for 1/4 vs 3/4 (in dark mode L1/L3 are the *same* luminance, differing only in hue - invisible for deuteranopes). The inset bar (height `size * level / 5`) is the only remaining discriminator, and comparing 2.8dp vs 8.4dp bars across a 53-week grid is not a usable read. The ordering is also non-monotonic: L2 is darker than L3 in light mode, then L4 is darker again.

## Proposed

Widget-level, in `daily_activity_heatmap.dart`: keep the inset bar and the empty-cell outline, but make the ramp pairwise distinct instead of only adjacent-distinct - e.g. a monotonic lightness ramp in one hue family per brightness mode (grey empty -> progressively deeper green in light, progressively lighter teal in dark), derived from the theme instead of raw hex, or drop to four states (empty + 3 levels) if a 5-step distinguishable ramp cannot be tuned. Add a palette test that asserts pairwise separation so the collision cannot silently return.

Do not change the grid geometry, legend layout (tracked separately) or the bar encoding.

## Acceptance

- [ ] Phone 375px light+dark: all five legend swatches are pairwise distinguishable (WCAG contrast >= 1.15:1 or CIE76 deltaE >= 8 for every pair), and no two levels share a colour
- [ ] Phone 375px: activity level remains readable without colour (inset bar still present) and the ramp is monotonic with activity within each brightness mode
- [ ] Desktop 1200px+: the same ramp is used; cell/pitch geometry is unchanged
- [ ] A widget test asserts pairwise distinctness of `_lightLevels`/`_darkLevels`
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
