# Heatmap "no activity" cells and legend swatch are invisible against the card surface

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-034940-6b63f1af/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261212-034940-6b63f1af/daily_activity_heatmap_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-034940-6b63f1af/daily_activity_heatmap_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-034940-6b63f1af/dashboard_screen_en_375_light.png (card surface reference)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_lightLevels/_darkLevels, ~lines 48-61)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_swatch, ~lines 369-395; _buildLegend, ~lines 397-422)

## Current
The level-0 ("no activity") colour is a fixed hex that does not track the theme:
`_lightLevels[0] = #F4F4F4` and `_darkLevels[0] = #101010`. Measured contrast:
- Light: #F4F4F4 vs the dashboard card surface #E7E0E8 (sampled from
  `dashboard_screen_en_375_light.png`) is ~1.02:1; vs the scaffold #FEF7FF in the
  heatmap golden it is ~1.06:1.
- Dark: #101010 vs the card surface #37343A (sampled from
  `dashboard_screen_en_375_dark.png`) is ~1.55:1; vs the scaffold #151218 in the
  dark heatmap golden it is ~1.03:1.

In every case the empty cell is far below the 3:1 non-text contrast minimum, and
in light mode it is effectively indistinguishable from the card. Empty days are
the overwhelming majority of the grid (the 53-week trailing year, 7 fixture days
with activity), so the matrix reads as blank space instead of a year of cells,
and the first legend swatch - the anchor of the 0-4 ramp - is equally invisible.

## Proposed
Widget-level change in `daily_activity_heatmap.dart` only. Derive level 0 from the
theme instead of a fixed hex, e.g. `theme.colorScheme.surfaceContainerHighest`
(or `theme.colorScheme.onSurface.withValues(alpha: 0.10)`) for both palettes,
keeping the four activity levels (`_lightLevels[1..4]`, `_darkLevels[1..4]`)
unchanged so the activity ramp and its alternating-luminance design stay intact.
The legend already reuses `palette[0]`, so the key follows automatically.

## Acceptance
- [ ] Phone 375px, light and dark: level-0 cells are visible as a matrix of rounded cells against the card surface (contrast >= 1.3:1 in both modes; currently ~1.02 light / ~1.55 dark against the card, ~1.06 / ~1.03 against the scaffold)
- [ ] Legend swatch 0 matches the grid's level-0 colour in both modes
- [ ] Activity levels 1-4 keep their current colours and remain distinguishable in en and es
- [ ] Desktop 1200px+: same colours and contrast; grid width is unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
