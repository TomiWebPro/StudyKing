# Large-touch-target variant reaches the phone bar but not the desktop rail

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-071010-49069a5d/app_shell_largeTargets_en_1200_light.png (1200px desktop, large targets)
- build/screenshots/20261214-071010-49069a5d/app_shell_en_1200_light.png (1200px desktop, baseline)
- build/screenshots/20261214-071010-49069a5d/app_shell_largeTargets_en_375_light.png (375px phone, large targets)
- build/screenshots/20261214-071010-49069a5d/app_shell_en_375_light.png (375px phone, baseline)
Source:
- lib/core/theme/app_theme.dart (iconButtonTheme minimumSize 56 when largeTouchTargets, ~lines 158-165; NavigationBarThemeData height 88, ~lines 331-332; NavigationRailThemeData has no largeTouchTargets branch, ~lines 353-364)
- lib/main.dart (StudyKingShell NavigationRail ~lines 868-893; bottom `NavigationBar` ~lines 917-936)

## Current
`largeTouchTargets: true` is a shipped accessibility setting meant to raise interactive targets to 56dp, but on the desktop shell it changes exactly one control: comparing `app_shell_largeTargets_en_1200_light.png` with `app_shell_en_1200_light.png`, the only differing region is the app-bar settings `IconButton` (48 → 56dp, box x≈1027-1162, y≈18-38 device px at 2x); the `NavigationRail`, its destination indicators, icons and labels are pixel-identical. On the phone shell the same variant grows the bottom `NavigationBar` from 80 to 88dp (theme `height: largeTouchTargets ? 88 : null`) and enlarges buttons. So the desktop's primary navigation ignores the setting while the phone's responds.

## Proposed
Decide one contract and apply it to both shell surfaces:
1. If the rail should honour the setting, thread `largeTouchTargets` into `NavigationRailThemeData` (e.g. destination padding / `minWidth` / indicator or icon size bump) so rail destinations visibly grow like the bar does; or
2. If rail destinations already satisfy the 56dp target, stop growing only the bar and document that `largeTouchTargets` applies to buttons/chips, not navigation, in both layouts.

Keep the existing 56dp app-bar icon button in both cases.

## Acceptance
- [ ] Phone 375px: large-target variant still enlarges buttons (no regression to the bar).
- [ ] Desktop 1200px+: the large-target variant changes the rail the same way it changes the phone bar, or neither navigation surface changes (decision documented in code).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
