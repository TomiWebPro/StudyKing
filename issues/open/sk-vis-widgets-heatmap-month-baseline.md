# Heatmap month band lifts both year labels onto a second baseline even when only the first collides

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_1200x1.0_light.png (1200px desktop, light)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_375x1.0_light.png (375px phone, light)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_es_1200x1.0_light.png (1200px desktop, es, light)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (monthBand, ~lines 231-277)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (endpoint rule ~line 251, `top: endpoint ? 0 : lineHeight` ~line 260)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (monthHeight = lineHeight * 2 + 4, ~line 184)

## Current

Every month label is drawn on one of two baselines (a 14dp step) and the baseline is chosen by identity, not by collision: `endpoint = i == 0 || i == monthLabels.length - 1`. Measured on the 2x golden: glyph rows are 47.0-54.5dp for the two endpoint labels and 61.0-71.0dp for all interior labels.

At 1200x1.0, the trailing "Oct 2026" occupies x=1104.5-1151.5dp while the last interior "Sep" ends at x=1035dp - a 70dp clearance, so the trailing label is lifted for no reason and reads as detached from the month scale. At 375x1.0 the same label sits at x=263.5-310.5dp with "Sep" ending at 186dp (77dp clearance). Only the leading label genuinely needs the lift: at 1200 "Oct 2025" spans 24-70.5dp and "Nov" starts at 46dp (24.5dp overlap). The band always reserves `lineHeight * 2 + 4` height for the second baseline even when only one label uses it.

## Proposed

Widget-level, in `monthBand`: compute each label's `x` and `width` first, then pick `top` by collision - default every label to `lineHeight`, lift `i == 0` to `0` only when `[x, x + width + 4]` intersects the next drawn label, and lift the last label only when it intersects the previous one. Keep the existing skip rule, `yearLeft`/`left` cursor and `PositionedDirectional` anchors unchanged; optionally shrink `monthHeight` when nothing is lifted.

## Acceptance

- [ ] Phone 375px (en/es, light/dark, 1.0x and 2.0x): the trailing year label shares the interior baseline (glyph-top delta <= 1dp) and no two month labels overlap
- [ ] Desktop 1200px+ (en/es, light/dark, 1.0x and 2.0x): same; the leading year label is lifted only when it actually overlaps the next label
- [ ] Month labels stay anchored to the week containing the 1st of the month (x positions unchanged)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass after re-baselining
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
