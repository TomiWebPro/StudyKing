# Heatmap weekday gutter letters sit one row below the rows they name

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_375x2.0_light.png (375px phone, text scale 2.0)
- build/screenshots/20261213-125555-c2408d63/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap, `weekdays`/`dayLabels`, ~lines 129-135)

## Current
The heatmap grid is laid out with row 0 = Monday (the comment at ~line 84 states this), but the gutter letters are built as
`final weekdays = DateFormat.EEEE(l10n.localeName).dateSymbols.NARROWWEEKDAYS;`
then indexed with a 1-based loop: `for (var i = 1; i <= 7; i++) i == 1 || i == 3 || i == 5 ? weekdays[i] : ''`.
`intl`'s `NARROWWEEKDAYS` is Sunday-first (`en`: `S M T W T F S`), so `weekdays[1]`, `[3]`, `[5]` are the letters for Monday, Wednesday and Friday, while the rows they are drawn on are Tuesday, Thursday and Saturday. The offset is one row for every locale (es shows its Tue/Thu/Sat letters on the same shifted rows). At 375px these one-letter labels are the only key to the grid rows, so a sighted user aligning "M" with the first row reads Monday's row as Tuesday's data; the error is invisible in a quick glance because the letters are still every other row.

## Proposed
Widget-level fix in `daily_activity_heatmap.dart`: keep the 7-entry list and the blank rows, but map each grid row to its own weekday symbol instead of indexing with the loop counter, e.g.
`final dayLabels = [for (var row = 0; row < 7; row++) row.isEven ? weekdays[(row + 1) % 7] : ''];`
(row 0 = Monday → CLDR index 1, row 2 = Wednesday → 3, row 4 = Friday → 5; Sunday wraps to index 0). This keeps the conventional M/W/F (en) and the locale's own letters (es) on the Monday/Wednesday/Friday rows and stays fully `DateFormat`-driven. Do not change the grid geometry, the cap on the axis text scale, or the month band.

## Acceptance
- [ ] Phone 375px en: the first grid row (Monday) carries "M", the third "W", the fifth "F"; rows 2, 4, 6 and 7 stay blank
- [ ] Phone 375px es: the same rows carry the Spanish locale's own letters, with no English fallback
- [ ] Phone 375px at text scale 2.0: letters stay centered in their rows, no clipping or overlap with the month band
- [ ] Desktop 1200px+: the gutter stays aligned with its rows while the grid scrolls horizontally
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
