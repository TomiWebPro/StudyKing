# Summary KPI row stays 2-up across the whole tablet range until exactly 1200px

Status: claimed by sk-fixer-5h at 2026-12-13T21:58:16Z
Shard: dashboard
Screenshots:
- build/screenshots/20261213-024214-88de2320/summary_row_en_375_light.png (375px phone, 2 columns)
- build/screenshots/20261213-024214-88de2320/summary_row_es_375_light.png (375px phone, es, 2 columns)
- build/screenshots/20261213-024214-88de2320/summary_row_en_1200_light.png (1200px desktop, 5 columns)
- build/screenshots/20261213-024214-88de2320/summary_row_es_1200_light.png (1200px desktop, es, 5 columns)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow.build, `bp` + `columns` ~lines 23 and 34)
- lib/core/utils/responsive.dart (ScreenBreakpoint + xsMax/smMax/mdMax ~lines 5-33; dashboardMaxWidth ~line 45)

## Current
`SummaryRow` chooses its column count from the *window* breakpoint: `columns = bp.isLg ? 5 : 2`, and `isLg` starts at exactly 1200px (`mdMax = 1200`). The row itself lives inside a LayoutBuilder whose width is capped at `dashboardMaxWidth = 1120`, so the width actually available to the tiles barely changes across the flip: a 1199px window gives the row ~1120dp and still renders 2 columns (two ~550dp tiles per row, three rows, the last tile spanning), while a 1200px window renders 5 columns (five ~208dp tiles, one row). Every width from 600 to 1199 - tablet landscape included - gets the sparse 2-up layout even though there is room for 3-5 tiles. The goldens show only the endpoints (375 = 2-up, 1200 = 5-up); no golden covers the intermediate range where the layout is wrong.

## Proposed
Widget-level change in `summary_row.dart`: derive `columns` from the LayoutBuilder's `constraints.maxWidth` rather than `MediaQuery` (e.g. 5 columns once `maxWidth >= 5 * 160 + 4 * gap`, 3 columns once `maxWidth >= 3 * 160 + 2 * gap`, otherwise 2). Keep the 5-across desktop row and the 2-up phone row pixel-identical. Add an intermediate size (e.g. 900px wide) to the `summary_row` golden matrix so the tablet layout is compared too.

## Acceptance
- [ ] Phone 375px: unchanged 2-up layout, orphan tile still spans, en/es.
- [ ] Desktop 1200px+: unchanged 5-across row.
- [ ] Tablet widths (e.g. 768/900/1100px): the row uses more than 2 columns when the available width allows it; no tile label overflows, and the column count no longer flips at an arbitrary window width while the row's own width is unchanged.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
