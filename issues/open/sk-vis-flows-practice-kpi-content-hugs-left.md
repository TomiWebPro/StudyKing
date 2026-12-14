# Practice KPI tiles stretch wide on tablet/desktop while their content hugs the left edge

Status: open
Shard: flows
Screenshots:
- build/screenshots/20261214-073434-5376d2a7/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261214-073434-5376d2a7/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261214-073434-5376d2a7/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-073434-5376d2a7/practice_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSummaryRow / _metrics / activity metrics, ~1133-1205)
- lib/core/widgets/metric_card.dart (MetricCard.build -> StatTile(startAligned: true), ~33-58)
- lib/core/widgets/stat_tile.dart (StatTile.build, ~78-118)
- lib/core/utils/responsive.dart (ResponsiveUtils.cardRows, ~70-92)

## Current
At multi-column widths each KPI card is `Expanded` to a full column of the 1024dp content
column, but `StatTile(startAligned: true)` left-aligns an intrinsically narrow
icon/value/label stack, so most of every card is empty surface:

- 1200px, `practice_screen_en_1200_light.png`: cards are ~328dp wide; measured ink width
  of the icon+value+label cluster is 100dp / 90dp / 51dp in the summary row (31% / 27% /
  16% of the card) and 54dp / 126dp / 86dp in the activity row (16% / 38% / 26%).
  The remaining 60-80% of each card is blank.
- 768px, `practice_screen_en_768_light.png`: 2-up cards are ~362dp wide with only
  28% / 25% ink - the effect is even stronger than at 1200px.
- 1920px: identical to 1200px because the body is capped at `flowMaxWidth` (1024dp).
- 375px: the 2-up cards are ~160dp wide and the content legitimately fills them, so
  this is a `md`+ layout problem only.

Professionally: three near-empty boxes per row, and the metric values are visually
lost inside them.

## Proposed
Make KPI content use the card width deliberately at `md`+ (widget-level change with a
screen-level opt-in):

- Add an optional parameter to `StatTile` (e.g. `contentAlignment` or `stretch`) that
  defaults to the current start-aligned behaviour, and forward it through `MetricCard`.
- In `practice_screen.dart`, when `ResponsiveUtils.breakpointOf(context)` is not `xs`,
  render KPI content centered horizontally in the card (or `spaceBetween`: icon at the
  start, value+label at the end). Keep 375px exactly as today.
- Do not change colors, typography, padding or column counts (768 stays 2-up; that
  stranded-tile problem is tracked separately).

## Acceptance
- [ ] Phone 375px: 2-up KPI layout unchanged; every tile's content stays inside its card at 1.0x/1.5x/2.0x text scale, `en` and `es`, light and dark, with no overflow stripes.
- [ ] Desktop 1200px+ (and tablet 768px): each KPI card's icon/value/label ink occupies at least 60% of the card width or is centered within +/-8dp of the card's horizontal center; all cards in a row share the same alignment; 1920px matches 1200px.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
