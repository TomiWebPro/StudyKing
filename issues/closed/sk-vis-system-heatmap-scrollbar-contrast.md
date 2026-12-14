# Heatmap scrollbar thumb is 1.79:1 in light mode (10.8:1 in dark) - the only scroll affordance is nearly invisible

Status: claimed by sk-fixer-5h at 2026-12-13T23:32:42Z
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375_light.png (375px phone, light)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_es_375_light.png (375px phone, es, light)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375x2.0_light.png (375px phone, light, 2.0x text)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (Scrollbar, ~lines 377-383; thumbVisibility: stripWidth < gridWidth)
- lib/core/theme/app_theme.dart (no ScrollbarThemeData in lightTheme() or darkTheme() - the Material default thumb colour is used)

## Current
At phone widths the 53-week grid is wider than the viewport, so the widget shows a
horizontal `Scrollbar` with `thumbVisibility: true` and reserves 12dp of bottom
padding for it. Measured from the PNG pixels in this run:

- Light: thumb `#BCBCBC` on the scaffold `#F7F9F6` = **1.79:1**; on the dashboard
  card surface `#EEF4F0` (where the heatmap actually ships) = **1.70:1**.
- Dark: thumb `#CCCCCC` on `#101C1E` = **10.83:1**.

WCAG 1.4.11 requires at least 3:1 for UI components, and this thumb is the only
visible affordance that the year grid can be scrolled horizontally - the grid opens
on the newest weeks and there is no fade, chevron or range caption. A light-theme
user cannot see it, while a dark-theme user sees a bright bar 10x more prominent
than the rest of the chart chrome. This is purely a light-theme colour failure; the
geometry and thumb visibility are correct.

## Proposed
System/theme-level change: add an explicit `ScrollbarThemeData` (or pass
`thumbColor`/`trackColor` on this `Scrollbar`) so the thumb is derived from the
theme instead of the Material default:
- `thumbColor`: `colorScheme.onSurfaceVariant` (or `onSurface` at full opacity)
  so it reaches >= 3:1 against both `surface` and `surfaceContainerLow` in both
  themes; keep the dark thumb near its current lightness.
- Optionally `trackColor: colorScheme.surfaceContainerHighest` and
  `thickness: 4` for a slightly clearer track, but the colour is the required fix.
Also mirror the same thumb colour on the month band scrolling if the band ever gets
its own scrollbar.

## Acceptance
- [ ] Phone 375px, light: scrollbar thumb measures >= 3:1 against both `#F7F9F6` (scaffold) and the dashboard card surface
- [ ] Phone 375px, dark: scrollbar thumb still >= 3:1 (currently 10.83:1, do not regress below 3:1)
- [ ] en and es goldens show the same thumb colour; 1.5x/2.0x text-scale goldens unchanged in geometry
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
