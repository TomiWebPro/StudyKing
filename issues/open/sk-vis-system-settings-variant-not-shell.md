# `app_shell_settings` goldens never render the shell

Status: open
Shard: system
Screenshots:
- build/screenshots/20261214-035553-12b1fcd9/app_shell_settings_en_375_light.png (375px phone)
- build/screenshots/20261214-035553-12b1fcd9/app_shell_settings_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-035553-12b1fcd9/app_shell_en_375_light.png (375px phone, control: shell visible)
- build/screenshots/20261214-035553-12b1fcd9/app_shell_en_1200_light.png (1200px desktop, control: rail visible)
Source:
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (_buildDashboardApp `initialRoute`/`routes` for variant `settings` ~lines 632-633, `home: shell ? StudyKingShell(...)` ~lines 634-639, variant loop ~lines 681-696)
- lib/main.dart (StudyKingShell, ~line 839)

## Current

The `app_shell_settings` matrix is built by `_buildDashboardApp(variant: 'settings')`, which keeps `shell: true` and `home: StudyKingShell(...)` but also sets `initialRoute: '/settings'` with `routes: {'/settings': (_) => const SettingsScreen()}`. `MaterialApp` builds the initial stack `['/', '/settings']`, so the opaque full-screen `SettingsScreen` route is pushed on top of the shell and covers it completely. In `app_shell_settings_en_375_light.png` the frame is the Settings list (AppBar with back arrow, theme/language/display rows) down to the bottom edge - there is no `NavigationBar`; in `app_shell_settings_en_1200_light.png` there is no `NavigationRail`. Measured shell-surface pixels (`#E3EDE8`): 0 in both settings PNGs vs 106,720 (375) and 345,567 (1200) in the matching `app_shell` baselines. So none of the `app_shell_settings_{en,es}_{375,1200}_{light,dark}` PNGs shows shell chrome, a selected destination, or the rail/content relationship, even though the family name promises a shell+settings state; the only thing these cells add over a plain Settings-screen golden is the invisible shell behind the route.

## Proposed

Decide what this family is meant to prove and make the fixture match its name:

- Option A (keep the name): render the Settings content inside the shell chrome instead of pushing a covering route - e.g. build `StudyKingShell(selectedIndex: <settings index>, bodyContent: SettingsScreen(...))` (or pass the settings body as the tab body) so the PNG shows the bottom bar / rail together with the Settings content.
- Option B (keep the render, fix the claim): drop `shell: true` (and the unused dashboard overrides) or rename the family to `settings_screen_*`, keeping `initialRoute`/`routes` so the back-arrow route context stays production-like.

Either way, add an assertion that the settings cells actually contain the shell chrome when the family keeps its `app_shell_` prefix (e.g. `find.byType(NavigationBar)`/`NavigationRail` or a pixel check), so the variant cannot silently bypass the shell again.

## Acceptance

- [ ] Phone 375px: `app_shell_settings_*` shows the bottom `NavigationBar` alongside Settings content, or the family is renamed so it no longer claims shell coverage
- [ ] Desktop 1200px+: the `NavigationRail` is visible in the shell-settings cell (same rename fallback)
- [ ] Golden test asserts shell chrome is present in `app_shell_settings` cells
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
