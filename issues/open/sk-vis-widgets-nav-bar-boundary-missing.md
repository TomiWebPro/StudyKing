# Bottom navigation bar has no boundary separator while the rail draws a divider

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-071010-49069a5d/app_shell_en_375_light.png (375px phone, light)
- build/screenshots/20261214-071010-49069a5d/app_shell_en_375_dark.png (375px phone, dark)
- build/screenshots/20261214-071010-49069a5d/app_shell_en_1200_light.png (1200px desktop rail, light)
- build/screenshots/20261214-071010-49069a5d/app_shell_highContrast_en_375_light.png (375px phone, high contrast)
Source:
- lib/core/theme/app_theme.dart (NavigationBarThemeData, ~lines 331-352: elevation 2, surfaceTintColor transparent, backgroundColor surfaceContainerHigh, no shadowColor)
- lib/main.dart (StudyKingShell: rail `VerticalDivider` ~line 894; `bottomNavigationBar` ~lines 917-936)

## Current
At 375 the bottom `NavigationBar` is a flat `surfaceContainerHigh` panel that butts against the `surface` page with no separator and no shadow: sampled at x=10 the page is `#F7F9F6` and the bar `#E3EDE8` in light (~1.08:1), `#101C1E` → `#213336` in dark (~1.35:1), a hard colour step with no gradient. The `elevation: 2` set in the theme is inert because M3's default shadow/tint colours resolve to transparent, so the intended elevation never renders. The desktop rail, by contrast, gets an explicit `VerticalDivider` (`outlineVariant`, thickness from `dividerTheme`, 2px in high contrast), so only one of the two shell surfaces has a visible boundary.

## Proposed
Widget/theme-level: give the bottom bar the same explicit boundary the rail has. Either wrap it in a `DecoratedBox`/`Container` with `Border(top: BorderSide(color: colorScheme.outlineVariant, width: Theme.of(context).dividerTheme.thickness ?? 1))`, or set `shadowColor`/`surfaceTintColor` on `NavigationBarThemeData` so the existing `elevation: 2` actually renders. Keep the rail divider as-is; in high contrast both boundaries should use the 2px divider thickness. No destination, label or layout changes.

## Acceptance
- [ ] Phone 375px: a 1px separator (2px in high contrast) is visible between content and the bottom bar in light and dark, matching the rail divider colour.
- [ ] Desktop 1200px+: rail divider unchanged (1px default, 2px high contrast).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
