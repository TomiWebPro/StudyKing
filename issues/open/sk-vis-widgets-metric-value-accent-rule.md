# MetricCard's value ignores its own accent, so peer KPI tiles have two color anatomies

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_en_1200_dark.png (1200px desktop, dark)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_es_375_light.png (375px phone, es)
Source:
- lib/core/widgets/metric_card.dart (MetricCard, ~lines 6-45)
- lib/core/widgets/stat_tile.dart (StatTile.build ~lines 76-110, _icon ~lines 70-74)
- lib/core/theme/app_theme.dart (kpiStyle, ~lines 90-97)
- lib/features/dashboard/presentation/widgets/summary_row.dart (five MetricCard call sites, ~lines 71-124)

## Current

`MetricCard` takes both `accent` and `valueColor`. `StatTile` paints the leading
icon with `accent`, but the number with `valueColor ?? kpiStyle(...)`, and
`kpiStyle` falls back to `colorScheme.primary` no matter what the tile's accent
is. In `summary_row_en_1200_light.png` the five 200x92 tiles are visual peers,
yet the number glyphs are all primary `#00665D` while the icons use each tile's
own accent: primary for Accuracy and Study time, tertiary `#89412C` for Daily
activity and Total questions, secondary `#28567F` for Topics. Three tiles are
therefore two-tone (colored icon, teal number) while two are single-tone, with
nothing in the widget explaining the difference. The same split appears in
`summary_row_en_1200_dark.png` (value `#79DFCB`, tertiary icon `#FBB597`,
secondary icon `#9DCCF3`), in es, and at 375; only the accuracy tile ever passes
`valueColor` (its `progressColor`), and at the golden's 85% that resolves to
primary anyway, so the one documented exception is invisible until the score
drops.

## Proposed

Widget-level change in `MetricCard`/`StatTile`: encode one color rule instead
of two overlapping inputs. Either (a) default the value to `accent` when
`valueColor` is null, so icon and number always agree, and let the accuracy tile
keep passing `progressColor` explicitly; or (b) drop `valueColor` from
`MetricCard` and expose a named semantic override (e.g.
`semanticValueColor`) used only where the number's color carries status. Keep
tints, padding, type sizes and labels unchanged. This is shared-widget scope:
the same rule then applies to every `MetricCard` consumer, so regenerate the
visual matrix and review the affected goldens rather than special-casing
`SummaryRow`.

## Acceptance

- [ ] Phone 375px: in `summary_row_{en,es}_375_{light,dark}.png` all five tiles follow the same rule (icon and value share one color, or both are neutral); no tile is two-tone while a peer is single-tone.
- [ ] Desktop 1200px+: same rule, five-across row keeps its current sizes and no overflow.
- [ ] Every value/background pair in the regenerated goldens still meets 4.5:1 contrast (light and dark).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (hand-written fakes, Riverpod overrides, i18n rules).
