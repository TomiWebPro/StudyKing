# StatTile overflows its tile at 1.5x-2.0x text scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:49Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375x1.0_light.png (375px phone, 1.0x)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200x1.5_light.png (1200px desktop, 1.5x)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200x2.0_light.png (1200px desktop, 2.0x)
Source:
- lib/core/widgets/stat_tile.dart (StatTile: fixed 20px icon plus unconstrained Text value/label in a Column, ~lines 26-39)
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSummaryRow: three Expanded StatTiles in a Row, ~lines 1093-1127; same pattern in the activity row, ~lines 1149-1175)
- lib/core/widgets/metric_card.dart (MetricCard wraps StatTile, ~lines 24-37)
- test/features/practice/presentation/screens/practice_screen_golden_test.dart (text-scale sweep drains RenderFlex overflow exceptions, ~lines 520-541)

## Current
StatTile lays out an icon, a KPI value (titleLarge, bold) and a bodySmall label in a Column with no maxLines, no overflow policy and no flexible text child. When its parent gives it a fixed share of a Row (three Expanded tiles on the practice summary row, two-up Wrap in SummaryRow), a 1.5x/2.0x text scale makes the value and label wider than the tile: the practice golden test documents that it has to drain RenderFlex overflow exceptions at those scales, and the 2.0x PNGs visibly clip the tile text. At 1.0x the same tiles fit, so the defect is purely the missing text-scale adaptation.

## Proposed
Make StatTile text-scale-safe: wrap both Texts in `Flexible` (or use `FittedBox(fit: BoxFit.scaleDown)` for the value) and set `maxLines: 2, overflow: TextOverflow.ellipsis` on the label, or switch the parent row to a `Wrap` below a width threshold. Prefer one fix inside StatTile so every consumer (practice summary/activity, SummaryRow, MetricCard) improves at once. Widget-level scope.

## Acceptance
- [ ] Phone 375px: summary_row at 2.0x shows all tiles with no clipped or overflowing text (golden regenerated without overflow stripes).
- [ ] Desktop 1200px+: practice summary and activity rows at 1.5x/2.0x drain no RenderFlex exceptions and labels remain readable.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
