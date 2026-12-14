# Heatmap legend and scrollbar stop short of the card's right edge and shift between locales

Status: claimed by sk-fixer-5h at 2026-12-13T23:31:22Z
Shard: widgets
Screenshots:
- build/screenshots/20261213-225656-6d78b124/daily_activity_heatmap_en_375_light.png (375px phone, en)
- build/screenshots/20261213-225656-6d78b124/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261213-225656-6d78b124/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261213-225656-6d78b124/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (stripWidth, ~lines 187-195)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (outer SizedBox width, ~lines 323-324)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_buildLegend Align, ~lines 456-458)

## Current
The widget sizes its whole column to `stripWidth + dayWidth + 4`, where
`stripWidth = max(1, (available / weekPitch).floor()) * weekPitch` discards the
remainder of the last week. At 375px the remainder is 7-11dp, and because the
legend is right-aligned inside that undersized column (`Align(
alignment: AlignmentDirectional.centerEnd)` in `_buildLegend`), the legend row
and the scrollbar track end 7-11dp short of the card's right content edge
(measured: content right edge 717px vs card padding edge 734px on the 2x en
golden). `dayWidth` is derived from the weekday labels, so it differs between
en and es: the legend's right edge shifts by ~6px (~3dp) when the locale
changes. At 1200px `fit < rowPitch`, so `stripWidth == available` and the
column fills the card - the same widget is flush at one width class and not at
the other. This is separate from the inter-cell horizontal gap problem: the
grid strip itself may stay at a whole number of weeks, only the outer column
(legend/scrollbar) needs the full width.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`: keep `stripWidth` as the
width of the scrollable week strip (whole weeks), but size the outer
`SizedBox` to the full `width` passed into `_buildGrid` (or to
`stripWidth + dayWidth + 4` only when that is larger). The grid stays
left-aligned via the existing `Align(centerStart)`; the legend's
`centerEnd` alignment then lands on the card's true right content edge in
every locale and at every width class. No palette, pitch or scroll changes.

## Acceptance
- [ ] Phone 375px: legend right edge and scrollbar track align with the card's right content edge (no 7-11dp dead space), identical x in en and es
- [ ] Phone 375px at 2.0x text: legend still right-aligned with no overflow (es included)
- [ ] Desktop 1200px+: full-year strip and legend unchanged (still flush, no horizontal scroll regression)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
