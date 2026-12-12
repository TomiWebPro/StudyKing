# Phone bottom bar silently highlights Home while the Settings tab is active

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: system
Screenshots:
- build/screenshots/20261212-031440-2cb4e765/app_shell_en_375_light.png (375px phone: bottom bar now has 5 destinations, Settings absent)
- build/screenshots/20261212-031440-2cb4e765/app_shell_es_375_light.png (375px phone, es: 5 destinations)
- build/screenshots/20261212-031440-2cb4e765/app_shell_en_1200_light.png (1200px desktop: NavigationRail with all 6 destinations incl. Settings)
Source:
- lib/main.dart (StudyKingShell.build, `selectedIndex: selectedIndex == 5 ? 0 : selectedIndex` ~line 933; `_buildDestinations` phone `all.take(5)` ~line 414; Settings tab `rootScreen: const SettingsScreen()` ~line 815-819)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (Settings pushed as a route on phone, ~line 22)
- lib/core/routes/app_router.dart (`AppRoutes.settings` route, ~line 167)

## Current
The shell now renders only 5 destinations on phone widths (`all.take(5)` drops Settings) while the NavigationRail at md+ keeps all 6 - confirmed by counting icon clusters in the PNGs (5 at 375, 6 in the 1200 rail). But `_selectedIndex` can still be 5 on a phone layout: the breakpoint is 840px (`ScreenBreakpoint.isTablet`), so rotating a tablet or narrowing a desktop window while the Settings tab is open keeps `_selectedIndex == 5`. In that state the NavigationBar is passed `selectedIndex: 0`, so the app shows the Settings screen while the bottom bar highlights **Home** - the navigation chrome actively states the wrong location. The same remap also means index arithmetic is duplicated in the shell (bar remaps 5->0, `_tabNavigators` keeps 6 entries) instead of there being one source of truth. Additionally Settings now has two different navigation models: a rail tab on wide layouts and a pushed route (with back button) from the dashboard header on phones.

## Proposed
System-level navigation cleanup in `StudyKingShell`:
- Do not remap `selectedIndex`. Either keep Settings as a destination at all widths (the previous 6-tab bar) or remove the Settings tab entirely (index 5) on all widths and always reach it through the header route; then the bar's index space and the tab list are identical by construction.
- If the 5-tab phone bar stays, render a defined state when the active tab is not in the bar (e.g. `selectedIndex: null` is unsupported, so show no indicator by using a distinct `NavigationBar` state or clamp the active tab to a real destination at resize time instead of lying at paint time).
- Make the wide and phone Settings entry points behave the same way (both tab or both route) so back-button behavior does not depend on window width.
- Add a golden with `StudyKingShell(selectedIndex: 5, ...)` at phone width and one at desktop width to lock the behavior.

## Acceptance
- [ ] Phone 375px: with the Settings screen active, no other destination is shown as selected (or Settings is itself in the bar); PNG added for this state
- [ ] Desktop 1200px+: rail selection matches the visible tab, and Settings is reachable identically (same back behavior) as on phone
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
