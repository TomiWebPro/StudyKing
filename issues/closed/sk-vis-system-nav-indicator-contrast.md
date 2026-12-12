# Selected nav destination indicator is nearly invisible (1.05:1 light, 1.53:1 dark)

Status: claimed by codex-study at 2026-12-12T10:39:34Z
Shard: system
Screenshots:
- build/screenshots/20261212-104231-c844b673/app_shell_en_375_light.png (375px phone, light)
- build/screenshots/20261212-104231-c844b673/app_shell_es_375_dark.png (375px phone, dark)
- build/screenshots/20261212-104231-c844b673/app_shell_en_1200_light.png (1200px desktop rail, light)
- build/screenshots/20261212-104231-c844b673/app_shell_highContrast_en_375_light.png (high-contrast reference)
Source:
- lib/core/theme/app_theme.dart (NavigationBarThemeData ~lines 260-270; NavigationRailThemeData ~lines 271-277)
- lib/main.dart (StudyKingShell, NavigationRail ~895-913 and NavigationBar ~922-939)

## Current
The Material 3 selected-destination pill has almost no contrast against the nav surface in both
themes: measured #E9DEF8 pill on #EDE6EE bar = ~1.05:1 in light, and #4B4358 pill on #2C292F
surface = ~1.53:1 in dark. WCAG 1.4.11 asks for >=3:1 for non-text state indicators, and in dark
mode the selected vs unselected label inks are also only ~1.3-1.5:1 apart, so the only remaining
selection cue is the outlined-to-filled icon swap. The high-contrast shell variant reaches
~6.05:1 (light) and ~6.30:1 (dark) with the same layout, which proves the normal theme's tonal
pairing (`surfaceContainerHigh` background + `secondaryContainer` indicator) is what fails.

## Proposed
System-level theme change: either move the nav bar/rail background to `surfaceContainer`
(one step away from the indicator) or switch the indicator to `primaryContainer`/`tertiaryContainer`
so the selected pill clears 3:1 against its own surface in both schemes. Keep the existing
high-contrast overrides. Add a contrast assertion or a golden for the selected destination in
light and dark so this cannot regress.

## Acceptance
- [ ] Phone 375px: selected destination pill is >=3:1 against the bottom bar in light and dark
- [ ] Desktop 1200px+: same threshold on the NavigationRail, including at text scale 1.0
- [ ] High-contrast variant stays >=6:1 and visually unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
