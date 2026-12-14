# Inactive switch track uses outlineVariant at 1.33:1 (light) / 2.51:1 (dark)

Status: claimed by sk-vis-build at 2026-12-14T03:47:41Z
Shard: system
Screenshots:
- build/screenshots/20261213-023701-a2af1f03/app_shell_settings_en_375_light.png (375px phone)
- build/screenshots/20261213-023701-a2af1f03/app_shell_settings_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-023701-a2af1f03/app_shell_settings_en_375_dark.png (375px dark)
Source:
- lib/core/theme/app_theme.dart (switchTheme ~200-216, cardTheme ~252-263)
- lib/features/settings/presentation/settings_screen.dart (SwitchListTile usages ~205-338)

## Current
The theme fills the unselected Switch track with `outlineVariant`
(`#c6d7d1` light, `#405858` dark). Against the page surface that is
**1.33:1 in light** and **2.51:1 in dark**, below the 3:1 WCAG 1.4.11 minimum
for identifying UI component states; the thumb (`onSurfaceVariant`) is
5.65:1 / 9.30:1, so an off switch reads as a floating dot with no track.
The settings screen is full of these switches and the color is present in bulk:
`app_shell_settings_en_375_light.png` contains 4,212 pixels of `#c6d7d1` and
0 pixels of `outline` `#647b76`. The same `outlineVariant` is the only border on
cards (CardTheme side), which sit as `#ffffff` on `#f7f9f6` (~1.06:1 fill), so
card edges are barely visible in light mode too. High-contrast themes are fine
here (outlineVariant 6.54:1 / 9.93:1) - this is a normal-theme problem.

## Proposed
Theme-level one-liner: resolve the unselected switch `trackColor` to
`colorScheme.outline` (3.44:1 light, 6.46:1 dark - both clear 3:1) instead of
`outlineVariant`, keeping `outlineVariant` for purely decorative dividers.
Optionally raise the CardTheme border side to `outline` in light theme (or give
cards `surfaceContainerLow` fill) so card boundaries stay visible at 0
elevation. No screen code needs to change.

## Acceptance
- [ ] Phone 375px: off-state switch track ≥3:1 against surface in both light and dark app_shell_settings goldens
- [ ] Desktop 1200px+: same at 1200px
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
