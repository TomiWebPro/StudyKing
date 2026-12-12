# Month band shows "Dec" twice and never says which year

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-042048-80721893/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-042048-80721893/daily_activity_heatmap_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-042048-80721893/daily_activity_heatmap_en_375_light.png (375px phone)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (`startDate`/trailing-year range ~lines 84-96; `_computeMonthLabels` ~lines 445-469; month band `Stack` ~lines 273-302)

## Current
The grid always spans a trailing year (52 weeks back from the Monday of the current week, ~53 columns), so it crosses two calendar years. `_computeMonthLabels` emits a label on every month change but only formats `MMM`, so at 1200px the band reads "Dec  Jan  Feb ... Nov  Dec": the first and last labels are pixel-identical "Dec" (verified: their 34x21 device-px bitmaps differ by 0 pixels) and no year is shown anywhere in the widget. On first glance the repeated month is ambiguous and the covered range is unknown. At 375px only part of the row is visible, so the reader sees a single "Dec" with no year at all.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`: add year context at year boundaries, e.g. render the first label of each year as "Dec 2025" (second line or suffix) and the final label as "Dec 2026", or the compact "Dec '25" / "Dec '26" form. Feed the wider string into the existing `monthWidths`/collision check so a label is skipped rather than overlapped when space is tight.

## Acceptance
- [ ] Desktop 1200px+ (en + es): both year boundaries are readable and no month label overlaps its neighbour.
- [ ] Phone 375px (en + es): no overlap; if the full year cannot fit, only the current year is shown at the right end.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
