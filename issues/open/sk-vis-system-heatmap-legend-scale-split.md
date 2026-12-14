# Heatmap legend mixes 2.0x text with 1.4x-capped swatches at large text scale

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_1200x2.0_light.png (1200px desktop, 2.0x text)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (axisScaler `clamp(maxScaleFactor: 1.4)`, ~lines 158-164)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (cellSize/rowPitch from the clamped label metrics, ~lines 180-195)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_buildLegend ~lines 450-475, called at ~line 401)

## Current
The heatmap caps its short axis labels at 1.4x (`axisScaler`) and derives
`cellSize = max(14, lineHeight)` and `rowPitch` from those clamped metrics, but
`_buildLegend` reuses the same `cellSize` swatches with the *unclamped*
`labelStyle` for "Less"/"More" (the comment at ~line 156 says the legend should
keep the user's scale). At 2.0x the key therefore splits into two scale systems:
measured from the current run's PNGs, the legend grows from 137x26 dp
(x 221-358, rows 504-555 device px) at 1x to 215x36 dp (x 147-362) at 2x, i.e.
the text doubles while the five swatches only grow 15 dp -> 21 dp (1.4x). The
legend now occupies 61% of the 350 dp strip on a phone, while the weekday/month
labels next to it stay at 1.4x. The level-0 swatch's `ink.withValues(alpha: .28)`
outline also stays a hairline on a 21 dp square, so "no activity" is the least
legible entry in the key at exactly the scale where legibility matters most.

## Proposed
Widget-level change in `daily_activity_heatmap.dart` - keep the legend at the
user's scale (as documented) but make it internally consistent:
- Compute the legend's own text metrics with `MediaQuery.textScalerOf(context)`
  and size the swatches from that line height (e.g. `legendCell =
  max(cellSize, legendLineHeight)`) instead of reusing the axis-clamped
  `cellSize`; or, alternatively, wrap the legend text in the same
  `axisScaler` if the axis cap is meant to be global.
- Keep "Less [5 swatches] More" on one line at 375 px in en and es; the Wrap
  already handles overflow, but with consistent metrics it should not need to.
- Leave the 7-row grid geometry untouched.

## Acceptance
- [ ] Phone 375px: at 2.0x text scale the legend swatch edge and the legend text grow by the same factor (within ~2 dp), and the legend stays on one row in en and es
- [ ] Desktop 1200px+: same consistent ratio at 1200x2.0, legend still at the inline end of the strip
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
