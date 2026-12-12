# Heatmap legend swatches don't match the grid and don't scale with text

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-103054-6b7f1b60/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-103054-6b7f1b60/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text scale)
- build/screenshots/20261211-103054-6b7f1b60/daily_activity_heatmap_es_375_light.png (375px phone, es)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (`_buildLegend`, ~lines 262-294; `_cellSize`/`_cellGap`, ~lines 29-30)

## Current
The grid draws 12x12 logical cells with radius 2 and a 14px column pitch (`_cellSize` + `_cellGap`), but the legend below draws fixed 10x10 swatches with the same radius 2 and a 12px pitch, so the key doesn't match what it explains. The legend text scales with the system text scaler (at 2.0x the label line is roughly 32px) while the swatches stay 10x10, leaving tiny squares beside oversized text. The legend also only labels the first swatch ("No activity"/"Sin actividad"); the four green activity levels have no "Less"/"More" anchors, so the direction of the ramp is unstated.

## Proposed
Share one set of constants between grid and legend: draw legend swatches at `_cellSize` (12) with radius 2 and the same 2px gap, and scale the swatch size with `MediaQuery.textScalerOf(context).scale(...)` (clamped, e.g. 10-24) so the key tracks the label text at 1.5x/2.0x. Add localized "Less"/"More" anchors around the ramp (new ARB keys `heatmapLess`/`heatmapMore`, en + es). Widget-level change in `_buildLegend`.

## Acceptance
- [ ] Phone 375px: legend swatches have the same size, radius and gap as grid cells
- [ ] Phone 375px at 1.5x/2.0x text scale: swatches grow with the label text, no clipping (es included)
- [ ] Desktop 1200px+: legend stays right-aligned and still matches the cells
- [ ] Ramp has a stated direction ("Less" ... "More") in en and es
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
