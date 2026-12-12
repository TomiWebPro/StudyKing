# Heatmap day details are only reachable through a 12x12 tooltip hit target

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone, heatmap embedded in the Activity card)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap `_cellSize`/`_cellGap` ~lines 29-30, `_buildCell` ~lines 239-260, week cell `SizedBox` ~lines 207-219)

## Current
Each active day is a 12x12 logical square (24x24 device px at the 2x goldens) whose
only interaction is a `Tooltip` (`_buildCell` returns
`Tooltip(message: _tooltipText(...), child: cell)`). There is no hit slop,
`InkResponse`, or gesture layer around it, so the long-press target is exactly the
painted square: 12x12 logical px, roughly a quarter of the 48dp minimum
(Material / WCAG 2.5.5). The tooltip is also the only place where attempts,
accuracy, focus time and sessions are exposed to sighted users - the per-cell
`Semantics` label helps screen readers only.

The cell is centred inside a `SizedBox(width: 12, height: rowPitch)` and the
columns have a 2px gap, so even the full pitch is only 14px wide by ~16px tall at
1x - there is no larger invisible area to hit either. On a phone, long-pressing a
12px square inside a horizontally scrollable grid is unreliable, and inactive
days have no interaction at all, so the card reads as non-interactive until a
press happens to land exactly on a cell.

## Proposed
Widget-level change in `daily_activity_heatmap.dart` - do not change the visual
grid:
- Wrap the grid `SizedBox(width: gridWidth)` (~lines 176-226) in a single
  `GestureDetector`/`Listener` with `HitTestBehavior.opaque`; map
  `localPosition` to `week = dx ~/ (_cellSize + _cellGap)` and
  `day = dy ~/ rowPitch` and show that entry's `_tooltipText` in a fixed
  one-line info row under the legend (or an anchored overlay). This makes every
  point of the grid tappable, with an effective target of the full pitch cell.
- Default the info row to today (or the most recent active day) so it always
  shows something, and give the selected cell a 1px outline so the selection is
  visible.
- Keep the per-cell `Semantics` label and add a `Semantics.onTap` (or
  `CustomSemanticsAction`) that selects the same entry, so assistive tech can
  reach the details too.
- Remove the per-cell `Tooltip` once the gesture layer exists (or keep it for
  mouse hover on desktop with the same message).

## Acceptance
- [ ] Phone 375px: tapping anywhere inside a day cell - including its 2px gap margin - shows that day's details; no dead zones in the grid
- [ ] Effective per-day target is the full pitch cell (>= 14x16 logical) and the selected day is visibly indicated
- [ ] Desktop 1200px+: hovering a cell still shows the same details
- [ ] Semantics: each day exposes an actionable onTap with the same details
- [ ] `es`: the info row uses the localized `heatmapTooltip` string, no overflow at 375px
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
