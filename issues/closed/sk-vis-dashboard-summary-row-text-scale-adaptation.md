# Summary KPI tiles break down at 2.0x text scale (label wraps, uneven heights, fixed icons)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-103054-6b7f1b60/summary_row_en_375x1.0_light.png (375px phone, 1.0x)
- build/screenshots/20261211-103054-6b7f1b60/summary_row_en_375x1.5_light.png (375px phone, 1.5x)
- build/screenshots/20261211-103054-6b7f1b60/summary_row_en_375x2.0_light.png (375px phone, 2.0x)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow `LayoutBuilder`/`Wrap`, ~lines 32-104)
- lib/core/widgets/metric_card.dart (MetricCard, ~lines 22-39)
- lib/core/widgets/stat_tile.dart (StatTile label `Text`, ~lines 26-40)

## Current
At 2.0x text scale the "Total Questions" label wraps onto two lines (OCR shows "Total" / "Questions") because the label `Text` in `StatTile` has no `maxLines`/overflow guard, while the other four labels stay on one line. The wrapped card grows (~352 device px tall vs ~288 for the other four, measured from the card outlines), so the KPI grid has visibly uneven tile heights. The icons also stay at their fixed 20px (tile) / heading size at 2.0x while the value and label text double, so they look undersized next to the text.

## Proposed
Make the summary tiles text-scale resilient: clamp the label to one line with `maxLines: 1, overflow: TextOverflow.ellipsis` (or give every tile in a run the same fixed height) and scale the tile icon with `MediaQuery.textScalerOf(context).scale(20)` (clamped, e.g. 20-32). Widget-level change in `StatTile`/`MetricCard` (or constrained in `SummaryRow` if the fix should stay dashboard-local).

## Acceptance
- [ ] Phone 375px at 1.0x/1.5x/2.0x: all five summary tiles have equal height and no label overflows its tile
- [ ] Icons grow with text scale (or stay fixed with a documented rationale)
- [ ] Spanish at 375px: longer labels ("Preguntas totales", "Tiempo de estudio") don't overflow
- [ ] Desktop 1200px+: 5-across row unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
