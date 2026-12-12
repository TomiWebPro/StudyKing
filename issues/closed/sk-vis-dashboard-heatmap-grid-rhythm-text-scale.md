# Heatmap grid loses its matrix rhythm at 1.5x/2.0x text scale (rows spread, columns don't)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375_light.png (375px phone, textScale 1.0)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x1.5_light.png (375px phone, textScale 1.5)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x2.0_light.png (375px phone, textScale 2.0)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap `_cellSize`/`_cellGap` ~lines 29-30, `rowPitch` ~line 146, week Row/Column ~lines 199-224)

## Current
The grid pitch is asymmetric and grows with text scale. Horizontally each week is
a fixed 12px cell plus a fixed 2px gap (14px pitch), but vertically `rowPitch` is
driven by the weekday-label line height:
`rowPitch = math.max(_cellSize, lineHeight) + _cellGap` (~line 146), and every
12px cell is centred inside a `SizedBox(height: rowPitch)` (~lines 206-219).
At 1.0x the line height is ~13px so `rowPitch` is ~15px and the grid still reads
as a matrix. At 2.0x the line height is ~27px, so `rowPitch` becomes ~29px: the
vertical gap between 12px cells is ~17px while the horizontal gap is 2px, and the
2.0x golden shows seven widely spaced rows of dots instead of the dense GitHub-
style block. The card also roughly doubles in height (~215px to ~330px) even
though nothing in it got wider. The weekday letters stay centred on their rows,
so the problem is only the grid geometry, not label alignment.

## Proposed
Widget-level (daily_activity_heatmap.dart). Keep the 12px cell and the 2px gap,
and decouple the row pitch from unclamped label growth, e.g.:
- clamp the label text scaler for the heatmap (`MediaQuery.withClampedTextScaling(
  maxScaleFactor: 1.3, child: ...)` around the label painters/columns) so
  `rowPitch` stays ≤ ~17px, or
- keep `rowPitch = _cellSize + _cellGap` and let the labels shrink/ellipsize
  (`maxLines: 1`) since the full day is already exposed through the cell's
  semantics/tooltip.

Either way the vertical pitch must stay close to the horizontal pitch so the grid
keeps reading as a matrix; do not enlarge the cells themselves.

## Acceptance
- [ ] Phone 375px at 1.0x/1.5x/2.0x: the vertical gap between cell rows is at most 2x the horizontal gap (grid reads as a matrix, not stripes), and no weekday or month glyph is clipped
- [ ] Heatmap card height at 2.0x does not exceed ~1.5x its 1.0x height
- [ ] Desktop 1200px+: layout unchanged, grid still aligned with its row labels, no overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
