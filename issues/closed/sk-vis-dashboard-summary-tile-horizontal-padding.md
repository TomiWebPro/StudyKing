# Summary metric tiles have no horizontal padding

Status: claimed by sk-fixer-5h at 2026-12-13T21:57:48Z
Shard: dashboard
Screenshots:
- build/screenshots/20261213-020445-2378659c/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261213-020445-2378659c/summary_row_es_375_light.png (375px phone, es)
- build/screenshots/20261213-020445-2378659c/summary_row_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow, ~line 39)
- lib/core/widgets/stat_tile.dart (StatTile, ~line 76)
- lib/core/widgets/gradient_container.dart (GradientContainer, ~line 20)

## Current
Each of the five metric tiles is a tinted `GradientContainer`, but `SummaryRow`
now passes `padding: EdgeInsets.symmetric(vertical: 8)` to every `MetricCard`,
so the horizontal padding is 0. In the goldens the icon, value and label start
about 1–2 logical px inside the 1px gradient border: on the 375px PNG `85%`
and `Accuracy` are flush with the tile's left border while roughly 100px of the
tile stays empty on the right; at 1200px each ~200px-wide tile shows the same
flush-left content. The same tight edge appears for `1,23 mil` / `Temas` in the
es golden. This came from the recent "fix dashboard layouts" change that
replaced `ResponsiveUtils.cardPadding(context)` (12–20px horizontal) with a
vertical-only inset to shorten the tiles.

## Proposed
Keep the compact vertical inset but restore a horizontal inset inside the tile
(widget-level change), e.g. `EdgeInsets.symmetric(horizontal: 10, vertical: 8)`
(or `EdgeInsetsDirectional.only(start: 10, end: 6, top: 8, bottom: 8)` if the
trailing space should be smaller). Update the `available` width used by the
`TextPainter` label measurement to `width - tilePadding.horizontal - 2` so the
`minLabelHeight` calculation still matches the real label box. The tile's outer
size and the row's 2-column / 5-column behavior stay unchanged.

## Acceptance
- [ ] Phone 375px: in `summary_row_en_375_light.png` and `summary_row_es_375_light.png`, the leftmost content of every metric tile has at least 8dp inset from the tile border, and no label wraps to more lines than today.
- [ ] Desktop 1200px+: in `summary_row_en_1200_light.png`, all five tiles keep equal heights and label baselines with the restored inset.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (hand-written fakes, Riverpod overrides, locale-aware number formatting via `number_format_utils`, no `toStringAsFixed` for UI)
