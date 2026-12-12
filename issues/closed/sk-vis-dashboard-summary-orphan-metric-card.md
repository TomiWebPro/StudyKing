# Summary metric grid leaves an orphan card on the last row

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z (took over from codex-vis-fixes, stale)
Shard: dashboard
Screenshots:
- build/screenshots/20261211-092751-1352f2ef/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-092751-1352f2ef/summary_row_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261211-092751-1352f2ef/summary_row_en_1200_dark.png (1200px desktop, dark)
- build/screenshots/20261211-092751-1352f2ef/summary_row_en_375_light.png (375px phone)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow.build, crossAxisCount map ~lines 45-53, Wrap ~lines 54-104)
- lib/core/utils/responsive.dart (ResponsiveUtils.breakpointOf, ~lines 22-28)
- lib/core/widgets/metric_card.dart (MetricCard, ~lines 19-57)

## Current
`SummaryRow` puts five `MetricCard`s in a `Wrap` with a column count of 2 at
xs, 3 at sm and 4 at md/lg. Five items never fill the last row:
- 1200px (4 columns): row 1 = Accuracy / Study Time / Daily Activity / Topics,
  row 2 = a single "Total Questions" card occupying only the first quarter.
  Pixel check on `summary_row_en_1200_light.png` (2x DPR): the second row has
  content only in x 0-581 device px (0-291 logical, exactly `itemWidth`); the
  other 873 logical px of the row are empty.
- 375px (2 columns): three rows of 2 / 2 / 1, the last card alone at half width.
The leftover card also has no visual relationship to the cards above it, so
the section reads as an unfinished grid rather than a deliberate group.

## Proposed
Widget-level (summary_row.dart): make every breakpoint produce full rows.
Simplest: use 5 columns at md/lg (5 cards in one row, `itemWidth` = (w - 4*12)/5),
3 at sm (3 + 2) and keep 2 at xs but let the fifth card span the full width
(width = constraints.maxWidth instead of itemWidth). Alternatively build the
rows explicitly with `Row` + `Expanded` and give the last row's single card
`flex: crossAxisCount` so it fills the row. Keep the 12px gap and do not change
MetricCard itself.

## Acceptance
- [ ] Phone 375px: no row has a lone half-width card - the 5th card spans the full row (or the grid uses an even layout)
- [ ] Desktop 1200px+: all five metric cards share one row (or the last row is completely filled), no empty quarter-row
- [ ] en and es render identically structured grids (labels may wrap differently), light and dark
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
