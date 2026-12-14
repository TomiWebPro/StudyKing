# Heatmap selection state has no golden, and a stale `_selectedDate` desyncs readout from highlight

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261214-074816-c9d8aa4d/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261214-074816-c9d8aa4d/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-074816-c9d8aa4d/daily_activity_heatmap_es_375x2.0_light.png (375px phone, es, 2.0x)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (`selected` fallback ~145-150; `daySwatch` selected outline ~295-311; detail readout ~464-476; `toggle` ~223-229)

## Current
All heatmap PNGs in the matrix render with `_selectedDate == null`, so neither the
2dp selected-cell outline nor the reserved detail line under the legend is ever
pixel-tested - a regression in their size, contrast or position would not appear
in any of the 32 heatmap goldens.

`_selectedDate` is also never reconciled when `widget.dailyTrend` changes (no
`didUpdateWidget`). When the selected day drops out of the data window (trailing-year
rollover, student/period change, shorter reload), `selected` silently falls back to
`days.last` (today, lines 145-150): the detail line and the `Semantics` value describe
today, but `daySwatch` only outlines `entry.date == _selectedDate`
(`_hasFocus && ... selected` otherwise), so no cell is highlighted. `toggle(selected)`
then treats today as unselected, and the next tap on today *selects* it instead of
clearing it.

## Proposed
Widget-level, in `daily_activity_heatmap.dart`:
- Reconcile the selection when the data changes: in `didUpdateWidget` (or a clamp in
  `build`) clear `_selectedDate` when it is no longer present in `days`.
- Expose an `initialSelectedDate` parameter (or add an interactive golden) so the
  golden matrix renders a selected day - outline, detail readout and live region - at
  375 and 1200, light/dark, en/es, including the 2.0x sweep.

## Acceptance
- [ ] Phone 375px: a golden with a selected day shows the selected outline and the detail line matching the Semantics value
- [ ] Desktop 1200px+: same
- [ ] Widget test: when `dailyTrend` updates and drops the selected date, the selection is cleared so readout and outline stay in sync
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
