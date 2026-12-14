# KPI unit suffix inherits the display number style in SummaryRow

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261213-055603-44e9abd6/summary_row_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow, Study Time MetricCard, ~lines 83-97)
- lib/core/widgets/stat_tile.dart (StatTile.build, value Text, ~lines 88-97)
- lib/core/theme/app_theme.dart (kpiStyle, ~lines 90-97)
- lib/features/dashboard/presentation/widgets/due_reviews_card.dart (value + suffix precedent, ~lines 41-48)

## Current

The Study Time tile builds one string with `l10n.hoursAbbreviation(...)`, so
`StatTile` paints the whole `12.5h` / `12,5 h` with `AppTheme.kpiStyle`
(`titleLarge`, bold, tabular figures). Measured on the 2x golden: the `h` ink
box is 40x65 device px while the digits are 27-44x62-63 px - the unit is the
same display size as the number. The same "KPI value + suffix" role in
`DueReviewsCard` renders its suffix in `titleSmall` + `onSurfaceVariant`
next to the `kpiStyle` number, so two KPI widgets on the same dashboard treat
their suffixes differently. Percent and compact counts keep full-size symbol
suffixes (`85%`, `1.23K`), so only the word-like hour unit is affected; in
`es` the NBSP also pushes the full-size unit further right.

## Proposed

Widget-level change in the shared KPI anatomy (not a screen redesign):
- Add an optional `unit` to `StatTile`/`MetricCard`, rendered after the
  number in `titleSmall` + `onSurfaceVariant` (baseline-aligned, same line).
- In `SummaryRow`, pass the formatted number as `value` and the hours unit
  as `unit` instead of embedding it with `hoursAbbreviation`.
- Keep `%` and compact suffixes (`K`, `mil`) inside the value unchanged, and
  keep the en/es spacing convention decided in the closed es-unit-spacing
  issue (NBSP in es).
Alternatively, build the value as `Text.rich` with a smaller unit span if a
new API is undesirable.

## Acceptance

- [ ] Phone 375px at 1.0x and 2.0x: the `h` unit ink height is at most 70% of the digit ink height in both `en` and `es`; the value stays on one line and never wraps
- [ ] Desktop 1200px+: same anatomy across all five tiles; no tile grows a row
- [ ] `85%` and `1.23K`/`1,23 mil` render exactly as today
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
