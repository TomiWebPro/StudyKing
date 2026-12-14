# Spanish names accuracy two ways: the Summary tile says "Exactitud", the rest of the app says "Precisión"

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/summary_row_es_375_light.png (375px phone, es)
- build/screenshots/20261213-055603-44e9abd6/summary_row_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261213-055603-44e9abd6/summary_row_es_1200x2.0_light.png (1200px desktop, es, 2.0x text)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_es_375_light.png (375px phone, es - same dashboard, tooltip/readout says "precisión")
Source:
- lib/l10n/app_es.arb (accuracy ~line 505; mentorAccuracy ~line 3372; heatmapTooltip ~line 3043; weakAreasAccuracy ~line 2166; accuracyTrend ~line 3082; recapAccuracy ~line 5673)
- lib/features/dashboard/presentation/widgets/summary_row.dart (accuracy MetricCard, label ~line 79)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_tooltipText / _semanticLabel, ~lines 477-496)

## Current
The Summary KPI tile in `summary_row_es_*.png` is labelled **"Exactitud"** (`accuracy`),
but the same statistic is called **"precisión"** everywhere else in Spanish: the heatmap
tooltip and its semantics value ("{accuracy}% precisión"), weak areas ("precisión < 60 %"),
the accuracy trend ("Tendencia de precisión"), the weekly digest, the recap and the CSV
column ("Precisión (%)"). A `grep -i` over `app_es.arb` gives 12+ occurrences of
"precisión" against only two of "Exactitud" (`accuracy`, `mentorAccuracy`). English is
consistent ("Accuracy" everywhere). The summary tile and the heatmap sit on the same
dashboard, so a Spanish user sees both words for one number in one screen. This mirrors
the accepted `sk-vis-system-es-settings-terminology` class of finding.

## Proposed
i18n copy fix only, no layout change: standardise on the majority term **"Precisión"** -
`accuracy` -> "Precisión" and `mentorAccuracy` -> "Precisión" in `lib/l10n/app_es.arb`
(or, if the product prefers "Exactitud", rename all 12+ other strings instead; pick one).
"Precisión" is the same length as "Exactitud" (9 characters), so the tile label wraps
exactly as today. Regenerate the localizations afterwards.

## Acceptance
- [ ] Phone 375px: `summary_row_es_375_light.png` shows "Precisión" on the first KPI tile, with the same tile height and no new wrapping
- [ ] Desktop 1200px+: same at 1.0x and 2.0x; no overflow in the 5-across row
- [ ] `grep -c 'Exactitud' lib/l10n/app_es.arb` is 0 (or, if the other direction is chosen, every accuracy string uses it); en/es key parity preserved
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (i18n en+es via ARB, locale-aware formatting via number_format_utils)
