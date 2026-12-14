# Navigation selection indicators ignore the AppRadius shape tokens

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-021919-6332bf1a/app_shell_en_375_light.png (375px phone, bottom NavigationBar)
- build/screenshots/20261214-021919-6332bf1a/planner_screen_en_375_light.png (375px phone, TabBar comparison)
- build/screenshots/20261214-021919-6332bf1a/app_shell_en_1200_light.png (1200px desktop, NavigationRail)
Source:
- lib/core/theme/app_theme.dart (navigationBarTheme, ~331; navigationRailTheme, ~353)
- lib/core/theme/app_theme.dart (tabBarTheme, ~166; segmentedButtonTheme, ~177; chipTheme, ~239)
- lib/core/constants/app_radius.dart (AppRadius.sm = 8)

## Current

The same "selected" affordance uses three different corner radii. Measured from the goldens at DPR 2 (logical dp): the bottom NavigationBar indicator is a stadium pill 63x32dp with radius ~16dp (radius = height/2), the 1200px NavigationRail indicator is ~55x32dp with radius ~13-14dp, while the planner TabBar indicator is 117x48dp with radius 8dp. `app_theme.dart` explicitly themes TabBar, SegmentedButton and Chip to `AppRadius.sm` (8dp) but sets no `indicatorShape` on `navigationBarTheme` or `navigationRailTheme`, so both navigation controls fall back to Material's default shapes. The shape of the highlight therefore changes between navigation, tabs and chips, and even between the rail and the bottom bar.

## Proposed

Theme-level (widget scope), in `app_theme.dart`: add `indicatorShape: AppRadius.roundedSm` to both `NavigationBarThemeData` and `NavigationRailThemeData`, leaving indicator colours, height, label behaviour and icon themes unchanged. If the stadium pill is intentional for navigation, make the rail and the bar use the same shape and document the exception in `AppRadius` instead of leaving two different defaults. No screen code changes.

## Acceptance
- [ ] Phone 375px: the selected bottom-nav indicator corner radius is 8dp, matching the tab pill and chip radius in `app_shell_en_375_light.png`
- [ ] Desktop 1200px+: the rail indicator uses the same radius as the bottom-nav indicator
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
