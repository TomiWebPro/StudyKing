# Heatmap leading edge starts mid-column and slices the first month label at large text scales

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-042048-80721893/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261212-042048-80721893/daily_activity_heatmap_en_375x1.5_light.png (375px phone, textScale 1.5)
- build/screenshots/20261212-042048-80721893/daily_activity_heatmap_es_375x2.0_light.png (375px phone, es, textScale 2.0)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap, `_scroll` controller ~line 36; reversed `SingleChildScrollView` ~lines 262-269)

## Current
The horizontal strip is a reversed scroll view (`reverse: true`), so on first paint it opens at `maxScrollExtent`. That offset is not a multiple of `rowPitch`, so the leading (left) edge lands in the middle of a week column instead of on a column boundary: the leftmost visible week is a partial cell (~half a column wide at 375px), not a whole one.

At textScale 1.5 and 2.0 that same offset also slices the first visible month label mid-word. Measured on the 2x PNGs: the label ink starts exactly at the scroll clip edge (x=54 device px in en, x=46 in es) and the visible fragment is only 19 device px wide, versus 37-55 device px for the intact month labels. At textScale 1.0 the first label starts at x=63 and clears the clip edge by ~20 device px, so this horizontal clipping is specific to the large-text variants (the vertical clipping filed in `sk-vis-dashboard-heatmap-labels-clip-at-large-text-scale` is a different defect with a different fix).

## Proposed
Widget-level change in `daily_activity_heatmap.dart`:
- After first layout, snap the initial scroll offset to a whole column: `offset = (maxScrollExtent / rowPitch).round() * rowPitch`, clamped to `[0, maxScrollExtent]`, keeping `reverse: true` and the existing controller.
- Optionally mask the leading edge of the strip with a 12-16px `ShaderMask` fade so any month label that still crosses the boundary fades out instead of being sliced.

## Acceptance
- [ ] Phone 375px (en + es, textScale 1.0/1.5/2.0): no partial week cell is the first thing in the strip, and no month glyph is cut at the leading edge (either fully visible or fully hidden).
- [ ] Desktop 1200px+: unchanged (the grid fits without scrolling and the first label aligns with the first column).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
