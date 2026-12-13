# Mentor app bar flips to the surfaceContainer scrim colour at 2x text while every other screen keeps a surface app bar

Status: claimed by codex at 2026-12-12T19:12:39Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-154938-be0cce3b/mentor_screen_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-154938-be0cce3b/mentor_screen_en_375_light.png (375px phone, 1x baseline)
- build/screenshots/20261212-154938-be0cce3b/mentor_screen_en_1200x2.0_dark.png (1200px desktop, 2x text, dark)
- build/screenshots/20261212-154938-be0cce3b/dashboard_screen_en_375x2.0_light.png (375px phone, 2x text, reference screen)
Source:
- lib/core/theme/app_theme.dart (AppBarTheme sets `scrolledUnderElevation: 0` and `surfaceTintColor: Colors.transparent` but no `backgroundColor`, ~lines 118-123)
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar builds an AppBar without a background colour, ~line 90)
- lib/features/mentor/presentation/mentor_screen.dart (message list `ListView.builder(reverse: true)`, ~line 1283)

## Current
At 2x text the entire top band of the Mentor golden is painted `surfaceContainer`: measured 144 physical px (72 logical, exactly `ScreenAppBar.heightFor` at 2x) are `#E9F1EC` in light and `#1C2D30` in dark, in `en` and `es` at both 375 and 1200. At 1x the same band is the scaffold `surface` (`#F7F9F6` / `#101C1E`). No other screen shows this band at any scale (checked every `x1.5`/`x2.0` PNG in the run): dashboard, tutor, planner, practice and lessons keep a surface-coloured app bar.

Cause: Material 3 resolves AppBar background to `surface` normally but to `surfaceContainer` in the `scrolledUnder` state. `AppBarTheme.scrolledUnderElevation: 0` removes the shadow but not that background swap. The Mentor message list is `reverse: true`, so as soon as the 2x content overflows, the viewport starts at maxScrollExtent and the app bar is permanently in the scrolled-under state. The same ScreenAppBar is fine on every forward-scrolling screen.

## Proposed
Pin the app bar background so scroll state no longer changes it: add `backgroundColor: colorScheme.surface` to `AppBarTheme` in `_baseTheme` (all four themes), or pass it explicitly from `ScreenAppBar`. Keep elevation 0. If a scrolled-under cue is still wanted, express it as a 1px `outlineVariant` bottom hairline rather than a full tonal band. Widget-level, one theme entry; no layout change and no per-screen edits.

## Acceptance
- [ ] Phone 375px: at 2x text the Mentor app bar is the same colour as at 1x (surface), with no `surfaceContainer` band at the top of the PNG; other screens unchanged
- [ ] Desktop 1200px+: same in `en`/`es` and light/dark
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
