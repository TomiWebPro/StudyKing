# App shell navigation chrome is never rendered in the golden matrix

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone: no bottom NavigationBar)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop: no NavigationRail)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone, es: no bottom NavigationBar)
Source:
- lib/main.dart (MainScreen.build ~line 765; shell Scaffold ~line 796; NavigationRail ~line 818; NavigationBar ~line 844; labelBehavior override ~line 851; _buildDestinations ~line 357)
- lib/core/theme/app_theme.dart (navigationBarTheme ~lines 141-147; navigationRailTheme ~lines 148-154)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (home: Scaffold(body: DashboardScreen(...)) ~line 538)

## Current
Every golden in the run renders a feature screen inside a bare `Scaffold`, so the
persistent app shell is absent from all 165 PNGs: no bottom `NavigationBar` on any
375px phone image and no `NavigationRail` on any 1200px+ desktop image. The shell is
the most-seen chrome in the app (6 destinations, en/es, light/dark) yet no shard can
ever audit it. The source already contains an unresolved contradiction a shell render
would expose: `AppTheme.navigationBarTheme` sets
`labelBehavior: NavigationDestinationLabelBehavior.alwaysShow`, but `MainScreen`
overrides it with `onlyShowSelected`, so unselected phone destinations render
icon-only and the theme value is dead. Rail sizing (`minWidth: 80`,
`labelType: all`) is likewise only checked by widget tests, never in a real layout.

## Proposed
Test-infrastructure plus shell-level change:
- Add `MainScreen` golden cells (en/es, light/dark) at 375px and 1200px, one per
  selected tab index (or at least index 0), reusing the existing hand-written
  fakes from the dashboard/mentor golden harnesses.
- Pick one label behavior: either keep `onlyShowSelected` and delete the dead
  theme value, or honor `alwaysShow` on phones and verify all six labels fit at
  375px in `es` ("Panel, Materias, Práctica, Mentor, Estudio, Ajustes").
- If the rail renders, confirm its `minWidth: 80` does not wrap any destination
  label at 1200px; otherwise raise it or switch to `extended` at `lg`.

## Acceptance
- [ ] Phone 375px: a MainScreen golden shows the bottom NavigationBar with all six destinations, en and es, light and dark; the chosen label behavior is the same in theme and widget (no override mismatch)
- [ ] Desktop 1200px+: a MainScreen golden shows the NavigationRail and every destination label renders on one line
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
