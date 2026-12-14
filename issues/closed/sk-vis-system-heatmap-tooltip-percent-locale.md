# Heatmap tooltip hardcodes `{accuracy}%`, so Spanish shows "85% precisión" where the app formats "85 %"

Status: claimed by sk-fixer-5h at 2026-12-13T23:29:50Z
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261213-055603-44e9abd6/summary_row_es_1200x2.0_light.png (1200px desktop, es - reference: the same dashboard renders "85 %" through the locale-aware helper)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_tooltipText ~lines 477-488; _semanticLabel ~lines 490-496; container value ~line 339)
- lib/l10n/app_es.arb (heatmapTooltip ~line 3043)
- lib/l10n/app_en.arb (heatmapTooltip ~line 3055)
- lib/core/utils/number_format_utils.dart (formatPercent / formatPercentWhole ~lines 18-36)

## Current
`_tooltipText` passes the raw rounded int into a template that appends the percent sign:
`l10n.heatmapTooltip(dateStr, entry.attempts, entry.accuracy.round(), focusStr, entry.sessions)`
with `"{date}: {attempts} preguntas, {accuracy}% precisión, ..."`. This bypasses
`number_format_utils`. Verified with the project's intl: `NumberFormat.percentPattern('es')`
renders `85\u00A0%` (NBSP before the sign), while the ARB string renders `85%`. The Summary
tile on the same dashboard already shows "85 %" (visible in the es golden), so the heatmap
is the odd one out. The same string feeds `_semanticLabel`, which is the tooltip, the
selected-day live-region readout and the grid's semantics value - so a Spanish screen
reader also announces the wrong typography. English is unaffected ("85% accuracy").

## Proposed
String/format fix, no layout change:
- In `_tooltipText`, pass `formatPercentWhole(entry.accuracy, l10n.localeName)` instead of
  `entry.accuracy.round()`.
- Drop the literal `%` from `heatmapTooltip` in both ARBs so the placeholder carries the
  whole formatted value: `"{date}: {attempts} questions, {accuracy} accuracy, ..."` /
  `"{date}: {attempts} preguntas, {accuracy} precisión, ..."`.
- Keep `entry.accuracy` rounding behaviour (0 fraction digits) as today.

## Acceptance
- [ ] Phone 375px, es: the cell tooltip and the selected-day readout read "85 % precisión" (NBSP), matching the Summary tile; en still reads "85% accuracy"
- [ ] Desktop 1200px+: the readout below the legend does not overflow at 1.0x/1.5x/2.0x with the slightly wider es string
- [ ] No `flutter analyze` warnings; the heatmap widget test expectation is updated and the affected golden tests pass
- [ ] Follows AGENTS.md (locale-aware number formatting via number_format_utils, no hardcoded units in ARB templates)
