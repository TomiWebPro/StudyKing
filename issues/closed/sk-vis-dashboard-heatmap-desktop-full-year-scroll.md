# Heatmap no longer fits a full year at 1200px: 5 weeks hidden behind an always-visible scrollbar

Status: claimed by codex-dec13 at 2026-12-13T00:03:23Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-210528-3e3b6d47/daily_activity_heatmap_en_1200_light.png (1200px desktop, 2400x800 @2x)
- build/screenshots/20261212-210528-3e3b6d47/daily_activity_heatmap_en_375_light.png (375px phone)

Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (rowPitch floor ~line 176, stripWidth ~lines 308-311, Scrollbar thumbVisibility ~line 372, extra 12dp scrollbar padding ~lines 374-376)

## Current
`rowPitch = max(24, cellSize + _cellGap)` pins every week column to 24dp, so
`gridWidth = 53 * 24 = 1272dp`. At the 1200px desktop golden the available width
(1200 - weekday-label column - 4) is ~1166dp, so `stripWidth` floors to 48 whole
weeks (1152dp): the 5 oldest weeks are unreachable without scrolling, and the
Scrollbar thumb is painted permanently (`thumbVisibility: stripWidth < gridWidth`)
with 12dp of bottom padding reserved for it. The widget previously fit the whole
year at desktop width; the 24dp pitch floor (added for touch targets) regressed it.
At 375px the same floor yields 10dp gutters between 14dp swatches at 1x text
(rowPitch 24 vs legend's 2dp gaps), which reads as scattered specks rather than a
matrix.

## Proposed
Widget-level, in `daily_activity_heatmap.dart`: make the pitch adaptive to the
available width instead of a hard 24dp floor, e.g.
`pitch = min(24, max(20, available / columns.length))`, `cellSize = pitch - _cellGap`.
At 1200px that gives ~21.9dp pitch and the full year fits with no scrollbar and no
hidden weeks; at 375px the pitch stays 24dp so the existing horizontal scroll and
touch-target behaviour are unchanged. Keep the scroll fallback (and its scrollbar)
only when the clamp bottoms out. Note the trade-off: desktop hit area drops from
24dp to ~22dp (still above WCAG 2.5.8's 24x24? no - 22dp is below it), so if 24dp
is a hard requirement, instead render the year in two stacked half-year rows at
widths >= 900dp so every week is visible without shrinking the pitch. Pick one and
document the compromise.

## Acceptance
- [ ] Phone 375px: unchanged scroll behaviour, pitch still 24dp, hit areas not smaller than today
- [ ] Desktop 1200px+: all 53 trailing-year weeks visible with no horizontal scrollbar (either via adaptive pitch >= 20dp or a two-row layout), card does not overflow
- [ ] Light/dark, en/es and 1.0x/2.0x text-scale variants keep the month band aligned with the week columns
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
