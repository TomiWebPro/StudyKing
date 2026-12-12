# Heatmap activity ramp is color-only with 1.1-1.9:1 between adjacent levels

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_lightLevels ~lines 32-37, _palette ~lines 45-48, _buildCell ~lines 239-260)
- lib/core/theme/app_theme.dart (color scheme used for the empty cell via surfaceContainerHighest)

## Current
The five heatmap states are the empty cell (`surfaceContainerHighest`, #E6E0E9) plus four hardcoded GitHub greens: #9BE9A8, #40C463, #30A14E, #216E39. Measured on the light golden against the card surface (#FEF7FF), the WCAG contrast ratios are 1.23:1 (empty), 1.37:1 (L1), 2.15:1 (L2), 3.15:1 (L3), 5.95:1 (L4); between adjacent states they are only 1.11:1 (empty-L1), 1.57:1 (L1-L2), 1.47:1 (L2-L3) and 1.89:1 (L3-L4). All adjacent pairs are far below the 3:1 required by WCAG 1.4.11 for graphics that carry meaning, and level is encoded by hue alone: a low-activity day is nearly the same luminance as a zero-activity day and collapses entirely for deuteranopia/protanopia users. The 2.0x golden uses the same palette. This is light-mode only; the dark-mode fixture bug is tracked separately.

## Proposed
Widget-level change in `daily_activity_heatmap.dart`, keeping the GitHub-style look in light mode:
- Rebuild the ramp as a luminance-stepped scale anchored to the theme (e.g. lerp from `surfaceContainerHighest` toward a dark primary/tertiary) instead of four fixed greens, so each step is at least 3:1 from the empty cell and adjacent steps are clearly separated.
- Add a non-colour cue for level > 0 (e.g. a 1px inner border that darkens with level, or a 1/2/3-dot pattern) so the level survives colour-vision deficiency.
- Mirror the ramp in dark mode from the same theme anchor so light and dark stay symmetric.

## Acceptance
- [ ] Phone 375px: the empty cell and each of the four activity levels are pairwise distinguishable, with at least 3:1 contrast between the empty cell and the lowest level and between adjacent levels (measured on the regenerated light and dark goldens)
- [ ] Phone 375px: activity level is readable without colour (non-colour cue present), verified with a deuteranopia simulation of the golden
- [ ] en and es use the same ramp; 1.5x/2.0x text-scale goldens keep the cells intact
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
