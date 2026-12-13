# Shell rail divider ignores the high-contrast divider thickness

Status: claimed by codex at 2026-12-12T19:08:31Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-154938-be0cce3b/app_shell_highContrast_en_1200_light.png (1200px desktop, high contrast)
- build/screenshots/20261212-154938-be0cce3b/app_shell_highContrast_en_1200_dark.png (1200px desktop, high contrast, dark)
- build/screenshots/20261212-154938-be0cce3b/app_shell_en_1200_light.png (1200px desktop, default theme baseline)
Source:
- lib/main.dart (StudyKingShell: `const VerticalDivider(width: 1, thickness: 1)`, ~line 919)
- lib/core/theme/app_theme.dart (dividerTheme thickness 1 in `_baseTheme` ~lines 339-342; high-contrast themes override it to thickness 2, ~lines 493-496 and ~lines 620-623)

## Current
In high contrast the app deliberately doubles every divider to 2 logical px for stronger separation, but the separator between the navigation rail and the content stays 1 logical px because the shell hardcodes `width: 1, thickness: 1`. Measured in the HC PNGs: the divider column is 2 physical px (1 logical) at x=224-225 in both light (`#414B49`) and dark (`#BAC5C2`), identical to the default-theme golden - while `dividerTheme.thickness` is 2. The boundary between navigation and content is therefore the only hairline left in the accessibility mode that exists to remove hairlines.

## Proposed
Derive the divider from the theme instead of literals, e.g. in `StudyKingShell`:
`final thickness = Theme.of(context).dividerTheme.thickness ?? 1;`
then `VerticalDivider(width: thickness, thickness: thickness)`.
Default theme keeps 1px, high contrast gets 2px; no other layout changes (the rail is 112 logical px wide, so one extra px of divider is negligible).

## Acceptance
- [ ] Phone 375px: unchanged (the rail only exists at >=840px; bottom navigation layout is identical)
- [ ] Desktop 1200px+: rail divider is 2 logical px in high contrast and 1 logical px in the default theme, in light and dark
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
