# Same accuracy KPI renders with 0, 1 or up to 2 decimals depending on the screen

Status: claimed by codex-study at 2026-12-12T10:38:20Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-053703-9ecbef64/summary_row_en_375_light.png (375px phone: accuracy tile reads 0.0%)
- build/screenshots/20261212-053703-9ecbef64/practice_screen_en_375_light.png (375px phone: activity accuracy reads 0%)
- build/screenshots/20261212-053703-9ecbef64/summary_row_es_375_light.png (375px phone, es: 0,0 %)
- build/screenshots/20261212-053703-9ecbef64/practice_screen_es_375_light.png (375px phone, es: 0 %)
Source:
- lib/core/utils/number_format_utils.dart (formatPercent defaults minFractionDigits = maxFractionDigits = 1, ~lines 18-28)
- lib/features/dashboard/presentation/widgets/summary_row.dart (MetricCard accuracy, ~line 67; no bounds passed so it takes the 1-decimal default)
- lib/features/practice/presentation/screens/practice_screen.dart (activity accuracy ~lines 1166-1171 passes 0/0; summary semantics ~line 751 passes only minFractionDigits: 0; recent-session score ~lines 1242-1247)
- lib/features/practice/presentation/widgets/practice_session_stats_bar.dart (score ~line 45; the non-zero branch passes 0/0 but the zero branch passes only minFractionDigits: 0)
- lib/features/dashboard/presentation/screens/topic_detail_screen.dart (five KPIs ~lines 129, 155, 163, 167, 171 pass only minFractionDigits: 0)

## Current

`formatPercent` defaults to exactly one decimal, but call sites override only one bound or both, so the same accuracy metric has no consistent precision:

- With the all-zero fixtures in this run, the Dashboard Summary tile renders `0.0%` (`summary_row_en_375_light.png`) while the Practice activity tile renders `0%` (`practice_screen_en_375_light.png`); in `es` that is `0,0 %` vs `0 %`.
- Several call sites pass `minFractionDigits: 0` without `maxFractionDigits`, so the max stays at the default 1: those can print `80.5%` right next to a whole-percent tile on the same screen (e.g. practice summary semantics vs the activity tile, the zero branch of the session stats bar, topic detail KPIs).
- Other call sites use the default 1 decimal for the same KPI (Dashboard summary, Mentor report accuracy, roadmap card progress).

Nothing documents which precision a KPI should use, so the same number changes width and separator across screens and locales.

## Proposed

Widget-level: define one precision policy in `number_format_utils.dart`. Either add `formatPercentWhole(value, locale)` (min = max = 0) for KPI tiles and keep `formatPercent` for detail values, or require both bounds explicitly (assert when only one is passed). Apply the chosen policy to KPI surfaces: Dashboard Summary accuracy, Practice activity/session stats, Practice results, topic detail. Keep one decimal only where precision is meaningful (e.g. mastery threshold detail rows). No layout change intended beyond the resulting text width.

## Acceptance

- [ ] Phone 375px: the Accuracy KPI shows the same number of decimals on Dashboard and Practice in `en` and `es` (zero fixtures render `0%` on both, or `0.0%` on both); no call site passes only one fraction bound
- [ ] Desktop 1200px+: identical precision at 1200 and no overflow in either locale
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (locale-aware number formatting, no `toStringAsFixed` for UI, i18n rules)
