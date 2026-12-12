# Spanish summary row mixes unit spacing: "85,0 %" sits next to "12,5h"

Status: claimed by codex-study at 2026-12-12T10:38:15Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-055609-815827d3/summary_row_es_375_light.png (375px phone, es)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow, ~line 75)
- lib/l10n/app_es.arb (hoursAbbreviation, ~line 4995)

## Current
In the Spanish summary row every value is locale-formatted, but the unit
spacing is inconsistent across the five KPI tiles:
`85,0 %` (Accuracy, intl's es percent pattern puts a space before `%`),
`12,5h` (Study Time, the ARB string is `"{hours}h"` with no space),
`1,23 mil` / `1,5 mil` (compact numbers, intl puts a space before `mil`).

So three units on the same row use two different conventions, and `12,5h`
is the odd one out. In English the row is consistent (`85.0%`, `12.5h`,
`1.23K`), which confirms this is es-specific. It is a small typographic
defect, but it is directly visible in the golden and in the app.

## Proposed
Widget/string-level, one-line fix: in `lib/l10n/app_es.arb` change
`"hoursAbbreviation": "{hours}h"` to `"{hours} h"` (a no-break space,
`\u00A0`, matches how intl renders the es percent and compact suffixes).
Keep `app_en.arb` as `"{hours}h"` so English stays tight.
Regenerate `app_localizations_es.dart` afterwards. No layout change is
expected; the tile value is inside a `FittedBox(fit: scaleDown)`.

## Acceptance
- [ ] Phone 375px es: Study Time reads `12,5 h` and sits consistently with `85,0 %` and `1,23 mil`; no overflow or clipping in the tile.
- [ ] Desktop 1200px+ es: same spacing, tile row still lays out without overflow.
- [ ] English goldens unchanged (`12.5h`).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the es summary-row golden).
- [ ] Follows AGENTS.md (locale-aware number formatting via `number_format_utils`, no `toStringAsFixed`).
