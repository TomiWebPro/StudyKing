# Heatmap floods screen readers with ~371 per-cell nodes and hides day details behind 12x12px long-press targets

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x1.0_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop)

Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (week loop ~lines 86-95; `_buildCell` ~lines 239-260; `_semanticLabel` ~line 309)
- lib/core/utils/responsive.dart (`minTouchTarget = 48.0`, ~line 151)

## Current
The heatmap always spans at least the trailing 52 weeks (`yearStart` is
`today - 52*7 - daysSinceMonday`, ~lines 70-78), so `weeksCount` is ~53 and the
grid renders ~371 day cells. Every cell is a 12x12 `Container` (static
`_cellSize = 12.0`) wrapped in its own `Semantics(label: ...)`, and days with
activity add a `Tooltip` that on touch only opens after a long press.

Consequences:
- A screen-reader user has to swipe past ~371 separate nodes to get from the
  heatmap heading to the next card; there is no grouped summary.
- On a phone the only way to see a day's details is long-pressing a 12x12pt
  square - a quarter of the project's own `ResponsiveUtils.minTouchTarget`
  (48dp), and the cells sit only 14pt apart so neighbouring targets overlap
  any larger invisible hit area.
- The same per-cell semantics are announced at 1.0x/1.5x/2.0x text scale; the
  2.0x golden shows the same grid, so scaling does not help.

This is distinct from `sk-vis-system-heatmap-attempts-labelled-sessions` (the
label wording) and `sk-vis-dashboard-heatmap-cells-touch-vertically` (visual
spacing).

## Proposed
Widget-level (`DailyActivityHeatmap`), keeping the 12px painted cells:
- Wrap the cell grid in `ExcludeSemantics` and expose one grouped node, e.g.
  `Semantics(container: true, label: l10n.heatmapSummary(totalQuestions, sessions, months))`
  (new ARB key), optionally one node per month with its total instead of one
  per day.
- For sighted touch users, either set `Tooltip(triggerMode: TooltipTriggerMode.tap)`
  on cells, or add a selected-day detail line below the grid (tap a cell selects
  it and shows date/attempts/accuracy in a full-width row), so details do not
  require a 12pt long press. Keep hover tooltips on desktop.
- Do not grow the grid: the horizontal scroll and the 12px paint stay as-is.

## Acceptance
- [ ] Phone 375px: the semantics tree under the heatmap contains at most ~15 nodes (one summary plus at most one per month) instead of ~371 (assert with a `SemanticsTester`); a touch user can reveal a day's details with a single tap, not a long press on a 12x12 square
- [ ] Desktop 1200px+: hover tooltips still work and the grid remains horizontally scrollable with unchanged cell visuals
- [ ] Summary/detail labels come from en and es ARB entries (no hardcoded English)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
