# KPI numbers use three different type scales across cards

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-073342-284d9552/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/summary_row_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/metric_card.dart (`Text(value, style: theme.textTheme.titleLarge…)`, ~lines 37–43)
- lib/features/dashboard/presentation/widgets/due_reviews_card.dart (`headlineMedium` KPI, ~lines 28–31)
- lib/features/dashboard/presentation/widgets/mastery_progress_card.dart (`_statColumn` → `headlineMedium`, ~lines 182–189)
- lib/features/dashboard/presentation/widgets/workload_card.dart (`headlineMedium` KPI, ~lines 72–75)
- lib/features/dashboard/presentation/widgets/plan_adherence_card.dart (`_stat` → `headlineSmall`, ~lines 94–100)

## Current
The same element role ("large KPI number over a small caption") is rendered with three
different text styles: `MetricCard` (shared widget, used by `SummaryRow`) uses
`titleLarge` (22px), while the dashboard's due-reviews, mastery and workload cards use
`headlineMedium` (28px) and the plan-adherence card uses `headlineSmall` (24px). All of them
apply `fontWeight: bold` and then differ again in colour (`primary`, per-metric accent,
`onSurface`). On one dashboard scroll the numbers therefore change size and weight between
cards, and the same KPI looks different on the dashboard versus the standalone
`summary_row` golden. All are hand-rolled instead of reusing the shared `MetricCard`.

## Proposed
Widget-level: define one KPI text token in `AppTheme` (e.g. `titleLarge` with
`FontWeight.bold` and `fontFeatures: tabularFigures`, or a custom `headlineSmall` extension)
and expose it as a shared `KpiText(value, {color, label})` widget in `lib/core/widgets/`
(or extend `MetricCard` with a `compact` variant). Migrate the four dashboard cards and
`MetricCard` to it. Keep `headlineMedium`/`headlineSmall` for true hero content (empty-state
titles, big scores inside detail sheets), not for repeated stat tiles. Use
`colorScheme.primary` for neutral KPIs and the semantic accent only where the colour carries
meaning (accuracy/score).

## Acceptance
- [ ] Phone 375px: all KPI numbers in dashboard cards and `SummaryRow` share one size/weight/colour rule in `en` and `es`
- [ ] Desktop 1200px+: same KPI scale, no card's number visually dominates another unless it is a hero element
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
