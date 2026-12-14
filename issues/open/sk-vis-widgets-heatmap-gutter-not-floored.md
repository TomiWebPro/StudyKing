# Heatmap cell gap is not floored on the horizontal axis

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_1200x2.0_light.png (1200px desktop, 2.0x text)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (cellSize/rowPitch/weekPitch, ~lines 171-195)

## Current
The widget declares one gap token, `_cellGap = 2.0` (line 44), but only the
vertical pitch uses it: `rowPitch = max(24, cellSize + _cellGap)` (line 181)
against `weekPitch = fit >= 20 ? min(fit, rowPitch) : rowPitch` (line 189).
The horizontal gutter is therefore `fit - cellSize`, unbounded below.

Measured on this run's goldens (2400x800 and 750x800 are 2x DPR):
- 375px @2.0x: cell 20dp, pitch 24dp both axes -> 4dp / 4dp gutters.
- 1200px @1.0x: cell 14dp, pitch 22dp horizontal vs 24dp vertical -> 8dp / 10dp.
- 1200px @2.0x: cell 20dp, pitch 22dp horizontal vs 24dp vertical -> **2dp / 4dp**.

Because `cellSize` grows with the axis label line height while `fit` shrinks as
the card narrows, the horizontal gutter keeps collapsing as width approaches the
`fit >= 20` threshold and reaches ~0dp there at 2.0x text, while the vertical
gutter never drops below `_cellGap` (it is 4dp at 2.0x). The same widget thus
shows equal gutters on phone and half-height gutters on desktop, and can fuse
columns into bars at large text scale.

## Proposed
Widget-level, in `daily_activity_heatmap.dart` only: derive the cell from the
final pitch instead of the pitch from the cell, e.g. compute `weekPitch` first
(as today) and then
`cellSize = min(max(14.0, lineHeight), weekPitch - _cellGap)`, and derive
`rowPitch` from that final `cellSize` so both axes keep at least `_cellGap`.
When `weekPitch` is 20dp at 2.0x this shrinks cells to 18dp rather than letting
them touch; at 375px nothing changes (pitch is already 24dp).

## Acceptance
- [ ] Phone 375px: unchanged (pitch 24dp, equal gutters at 1.0x and 2.0x text).
- [ ] Desktop 1200px+: horizontal and vertical gutters differ by at most 1dp at 1.0x and 2.0x text.
- [ ] Widget test sweeping LayoutBuilder widths 375/800/1074/1200 at textScale 2.0 asserts `pitch - cellSize >= _cellGap` on both axes.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
