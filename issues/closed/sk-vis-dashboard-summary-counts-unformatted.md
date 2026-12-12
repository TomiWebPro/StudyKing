# Summary KPI counts are interpolated raw instead of through the locale-aware number helpers

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/summary_row_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow `MetricCard` values, `'$dailyActivity'` ~line 76 and `'$topicsStudied'` ~line 85; `totalAttempts` already uses `formatCompactNumber` ~line 94)
- lib/core/utils/number_format_utils.dart (`formatCompactNumber` / `formatDecimal`)

## Current
The Summary tiles render two of their five values with plain Dart interpolation: `value: '$dailyActivity'` and `value: '$topicsStudied'`. The golden fixtures only exercise zero values, so `summary_row_en_375_light.png` shows two bare `0`s next to tiles that go through the helpers (`0%`, `0.0h`, `0` via `formatCompactNumber`), and the defect is invisible there - but as soon as a counter reaches four digits the tile prints `1234` with no grouping, in every locale. Intl's decimal pattern gives `1,234` in `en` and `1.234` in `es`; AGENTS.md explicitly forbids bypassing `number_format_utils` for user-facing numbers (`toStringAsFixed` and raw interpolation both ignore the locale). The same unformatted string is also what `MetricCard` puts in its Semantics label (`'$label $value'`), so screen readers get the ungrouped number too.

## Proposed
Route both counts through the existing helpers with the active locale, matching the neighbouring tile: `formatCompactNumber(stats.dailyActivity, l10n.localeName)` and `formatCompactNumber(stats.topicsStudied, l10n.localeName)` (or `formatDecimal(value.toDouble(), l10n.localeName, maxFractionDigits: 0)` if exact counts are preferred over K/M compaction). No layout change intended. Add a golden/widget fixture with a 4-digit count so the case is covered. Widget-level change in `summary_row.dart`.

## Acceptance
- [ ] Phone 375px: with `dailyActivity=1234` / `topicsStudied=1234` in the fixture, `en` renders `1,234` or `1.2K` and `es` renders `1.234` or `1,2 mil` - never a bare `1234`; the Semantics label carries the same formatted string
- [ ] Desktop 1200px+: identical formatting, tile does not overflow with 4-digit values
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (locale-aware number formatting, Riverpod overrides, hand-written fakes, i18n rules)
