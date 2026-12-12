# Heatmap hides 60-70% of the year behind an invisible horizontal scroll

Status: claimed by codex-study at 2026-12-12T10:38:14Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-064817-62c88600/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261212-064817-62c88600/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261212-064817-62c88600/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-064817-62c88600/daily_activity_heatmap_en_1200_light.png (1200px desktop, no scroll)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (SingleChildScrollView, ~lines 360-375)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (stripWidth, ~lines 297-304; page(), ~lines 198-212)

## Current
The 53-week grid is horizontally scrollable on phone widths, but nothing on
screen says so. Measured at 375px (golden is 2x): rowPitch 16 at 1x gives
`stripWidth = floor(344/16)*16 = 336` of `gridWidth = 53*16 = 848` - only 21
of 53 weeks (39.6%) are visible. At 2x text (rowPitch 22) only 15 of 53 weeks
(28%) fit. The viewport is a whole number of weeks and opens at the newest
week, so the left edge shows a complete column and a complete month label
("Jun" at 1x, "Aug" at 2x) - the chart looks like it starts there. There is no
Scrollbar, edge fade, chevron or range caption; the only paging mechanism is
the `Semantics` `onScrollLeft/onScrollRight` action (lines 327-328), which a
sighted touch user never sees.

## Proposed
Widget-level, in `daily_activity_heatmap.dart`: when `stripWidth < gridWidth`,
add a visible affordance around the existing `SingleChildScrollView`:
- wrap it in a `Scrollbar(controller: _scroll, thumbVisibility: true)` (thin,
  horizontal) so the position/remaining range is always visible, and/or
- paint a leading-edge gradient (`ShaderMask`/`IgnorePointer` overlay) plus a
  compact chevron `IconButton` wired to `page(rtl ? -1 : 1)` (the existing
  paging helper) to jump to earlier weeks.

When the whole grid fits (desktop 1200px) render exactly as today - no
scrollbar, no chevron. Keep the month band and the semantics actions
unchanged.

## Acceptance
- [ ] Phone 375px: a visible scroll affordance (scrollbar thumb and/or edge fade + chevron) is present whenever the grid is wider than the viewport, in en and es, light and dark; tapping it reveals earlier weeks
- [ ] Desktop 1200px+: no affordance is rendered because the full 53-week grid fits; layout identical to today
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (hand-written fakes, Riverpod overrides, i18n rules)
