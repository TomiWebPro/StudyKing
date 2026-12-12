# Summary KPI tiles reserve a second label line at 2x measured from the half-width column

Status: claimed by codex-study at 2026-12-12T10:38:15Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-093353-5d7f8868/summary_row_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-093353-5d7f8868/summary_row_en_375x1.5_light.png (375px phone, 1.5x text)
- build/screenshots/20261212-093353-5d7f8868/summary_row_en_1200x2.0_light.png (1200px desktop, 2x text)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (label TextPainter loop, ~lines 36-61; cardRows call ~line 62)
- lib/core/utils/responsive.dart (ResponsiveUtils.cardRows, ~lines 57-79)

## Current
`SummaryRow` measures one `labelHeight` with a `TextPainter` at the width of a card in the narrow grid:

```dart
final columns = bp.isLg ? 5 : 2;
final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
final available = width - ResponsiveUtils.cardPadding(context).horizontal - 2;
```

That single height is then passed as `minLabelHeight` to all five `MetricCard`s. On a 375px phone at 2.0x text the inner width is ~133.5dp: the only label that wraps there is "Total Questions" (~185dp), and it is rendered in the fifth card, which `cardRows` gives the full row (~343dp inner) where it fits on one line. So all five tiles reserve a two-line label box that none of them uses: in the 2x golden every label is a single ink band, yet each card keeps the extra line (~35dp of empty space per tile, measured from label ink bottom to card bottom: ~30-31 device px at 1x/1.5x vs ~99 device px at 2x). At 1200px/2x the five-column layout genuinely needs the two-line height, so the same formula is correct there - the reservation is only wrong at phone width where the last card spans the row.

## Proposed
Widget-level, in `summary_row.dart`: derive the label height per row from the widths the cards in that row actually get (two half-width cards for the first rows, full width for the spanning last row) and pass that row's max to its `MetricCard`s; or give `MetricCard` a per-card `minLabelHeight` computed at its own laid-out width. Keep `FittedBox` value handling and the `IntrinsicHeight` row equalisation unchanged. Expected result: at 375/2x the cards shrink to the single-line label height (same as 1x/1.5x rhythm) while the 1200/2x five-across row keeps the wrapped-label height it needs.

## Acceptance
- [ ] Phone 375px at 2x (en and es): the space below the label inside a KPI tile is no larger than at 1x/1.5x, all five tiles still have equal heights within a row, and no label is clipped or ellipsized
- [ ] Desktop 1200px at 2x: five-across row keeps equal heights and the wrapped "Total Questions"/"Preguntas totales" label is fully visible
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
