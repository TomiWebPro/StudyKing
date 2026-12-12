# Daily activity heatmap axis labels clip at large text scales

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z (took over from codex-vis-fixes, stale)
Shard: dashboard
Screenshots:
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_en_375x2.0_light.png (375px phone, textScale 2.0)
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_en_375x1.5_light.png (375px phone, textScale 1.5)
- build/screenshots/20261211-073342-284d9552/daily_activity_heatmap_en_375_light.png (375px phone, textScale 1.0)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (DailyActivityHeatmap, weekday label column ~line 112, month label band ~line 203, legend ~line 224)

## Current
The weekday letters (M/W/F) and month labels are hardcoded at `fontSize: 8` and placed inside fixed-height boxes: each weekday row is a 12px-high `SizedBox` and the month band is a 14px-high `Stack`. At textScale 1.5/2.0 the glyphs grow (~19px line height at 2.0) but the boxes do not, so the labels are vertically clipped to fragments in the x2.0 golden (M/W/F render as dashes, Nov/Dec lose their bottoms). Even at textScale 1.0, 8px text is below Material's `labelSmall` (11px) and hard to read on a 375px phone; the legend text uses the same 8px size.

## Proposed
Widget-level (daily_activity_heatmap.dart): replace the hardcoded 8px sizes with `theme.textTheme.labelSmall` (or ~10-11px) and derive the reserved heights from the scaled text metrics instead of constants, e.g. row height = `max(_cellSize, textScaler.scale(labelFontSize) * 1.4)` and month band height = scaled line height + 2. If micro-labels should not grow unbounded, clamp with `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3)` around the label areas. Keep the 12px heatmap cells unchanged so the grid still aligns with the row labels.

## Acceptance
- [ ] Phone 375px: at textScale 1.0, 1.5 and 2.0 the M/W/F labels and month labels render fully (no clipped glyphs), the grid stays vertically aligned with its row labels, and no RenderFlex overflow occurs.
- [ ] Desktop 1200px+: heatmap card lays out without overflow and labels do not overlap the grid.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
