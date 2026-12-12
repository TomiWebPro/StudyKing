# Heatmap cells have no vertical gap, so each week reads as a solid bar

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z (took over from codex-vis-fixes, stale)
Shard: dashboard
Screenshots:
- build/screenshots/20261211-092751-1352f2ef/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-092751-1352f2ef/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261211-092751-1352f2ef/daily_activity_heatmap_en_375x2.0_light.png (375px phone, textScale 2.0)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap, `_cellSize`/`_cellGap` ~lines 26-27, weekday label column ~lines 112-129, week Column of cells ~lines 136-173)

## Current
Each week is a `Column` of seven 12x12 cells with no vertical spacing, while
the horizontal gap is 2px (`Padding(right: _cellGap)`). Consecutive active days
therefore merge into one continuous 12px-wide, 84px-tall bar; the 2px corner
radius is only visible on the outermost corners. Pixel check on
`daily_activity_heatmap_en_375_light.png` (2x DPR): a column with five
consecutive active days is one uninterrupted green run of exactly 120 device
px (5 x 24), i.e. zero gap between rows, while neighbouring columns are
separated by 4 device px. The weekday label rows (fixed 12px `SizedBox`es)
share the same zero-gap rhythm, so the grid looks like vertical stripes
instead of the GitHub-style cell matrix it is modelled on.

## Proposed
Widget-level (daily_activity_heatmap.dart): reserve a vertical gap as well.
E.g. keep `_cellSize = 12` and wrap every cell in `Padding(vertical: 1)` (or
use a row height of `_cellSize + _cellGap` with a 12px square), and change the
weekday label `SizedBox(height: _cellSize)` to the same `_cellSize + _cellGap`
so labels stay centred on their row. If the extra 7px of height is a concern,
a 1px vertical gap (grid height 91 instead of 84) is already enough to break
the bars. Do not touch the horizontal gap or the cell colours.

## Acceptance
- [ ] Phone 375px: at textScale 1.0, 1.5 and 2.0 every row of cells is visually separated by the same gap as the columns (no continuous multi-day bar)
- [ ] Weekday labels (M/W/F, L/X/V) stay vertically aligned with their row after the height change
- [ ] Desktop 1200px+: heatmap still lays out without overflow and the grid keeps its alignment with the label column
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
