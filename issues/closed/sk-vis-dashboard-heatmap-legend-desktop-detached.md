# Heatmap legend is pinned to the card edge on desktop, ~185 px away from the grid it explains

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-034940-6b63f1af/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-034940-6b63f1af/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261212-034940-6b63f1af/daily_activity_heatmap_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_buildLegend, ~lines 397-422)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (gridWidth, ~line 178; legend call, ~line 356)

## Current
`_buildLegend` returns `Align(alignment: AlignmentDirectional.centerEnd, child: Wrap(...))`
inside the full-width parent column, so the legend is aligned to the widget's
right edge rather than to the heatmap grid. On the 375px golden that is harmless
because the 53-week grid overflows the viewport and the legend's right edge
coincides with the visible right edge of the grid. On the 1200px golden the grid
ends at x~869.5 logical (measured: last cell column at 1739 device px) while the
legend spans x~1054-1191 - a measured 184.5 logical px gap between the grid and
its own key. Inside the dashboard card (max content width 1120) the gap grows to
roughly 300 px. The key therefore drifts away from the chart exactly on the
layouts where there is the most room, and its alignment differs between phone
and desktop.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`: constrain the legend to the
grid's width and keep the end alignment, e.g. wrap it in
`ConstrainedBox(constraints: BoxConstraints(maxWidth: dayWidth + 4 + gridWidth))`
(dayWidth is already computed for the weekday gutter) before the `Align`. On
phone the constraint is larger than the viewport so the current behaviour is
preserved; on desktop the legend ends under the last heatmap column. No colour,
text or cell-size change.

## Acceptance
- [ ] Phone 375px: legend stays at the right edge of the visible heatmap area (unchanged) in en and es
- [ ] Desktop 1200px+: the legend's right edge is within ~12 logical px of the grid's right edge (currently ~185 px away)
- [ ] Legend still shows Less -> 5 swatches -> More with the same 4px spacing
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
