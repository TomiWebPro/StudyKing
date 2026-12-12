# Text-scale sweep never runs in dark theme; app shell, states and overlays are never swept at all

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: system
Screenshots:
- build/screenshots/20261212-035849-9ad3b224/app_shell_en_375_light.png (375px phone; shell has only 8 PNGs, no text-scale cell)
- build/screenshots/20261212-035849-9ad3b224/mentor_screen_en_375x2.0_light.png (375px phone, en, 2.0x; the only theme ever swept)
- build/screenshots/20261212-035849-9ad3b224/mentor_screen_en_375_dark.png (375px phone, dark; 1.0x only)
- build/screenshots/20261212-035849-9ad3b224/mentor_error_en_375_light.png (error surface; 1.0x only)
Source:
- test/helpers/visual_goldens.dart (visualMatrix: `if (mode == ThemeMode.dark || !sweep.contains(size)) continue;` ~line 64; sizes/sweep defaults ~lines 40-48)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (`visualMatrix('app_shell', ..., sweep: const [])` ~lines 618-628)
- test/features/visual_states_golden_test.dart (`sweep: const []` for state surfaces ~line 167, overlays ~line 194, RTL ~line 234)
- lib/main.dart (StudyKingShell NavigationBar ~lines 930-943, NavigationRail ~lines 907-921)
- lib/core/theme/app_theme.dart (navigationBarTheme labelSmall ~lines 214-223, navigationRailTheme minWidth: 80 ~line 229)

## Current
Zero of the 477 PNGs in this run combine a text scale with dark theme: every `x1.5`/`x2.0` file is `_light`. `visualMatrix` renders the 1.0x cell for both themes but then `continue`s before the sweep when `mode == ThemeMode.dark` (visual_goldens.dart:64), and the manually looped screens (lesson_list, mentor, planner, practice, tutor, dashboard) do the same. The app shell is worse: it has only 8 PNGs (en/es x 375/1200 x light/dark) because its matrix passes `sweep: const []`, and the new state-surface, overlay and RTL matrices all pass `sweep: const []` as well. This is the highest-risk combination left unrendered: the phone NavigationBar packs 5 destinations into 375dp (~75dp each) with `alwaysShow` labels at `labelSmall` 11sp (main.dart:930-943, app_theme.dart:214-223), so at 2.0x "Materias"/"Práctica" need roughly 80-90dp and cannot fit 75dp; the rail's `minWidth: 80` (app_theme.dart:229) likewise cannot fit "Dashboard"/"Practice" at 2.0x. Dark mode changes every surface colour, and error messages are the longest strings in the app, so clipping and contrast at large text are exactly what is never rendered.

## Proposed
Matrix-level change (test-only), no production UI change required by itself:
- In `visualMatrix`, render the scale sweep for dark too, but keep dark to the phone size only (e.g. `if (mode == ThemeMode.dark && size != phone) continue;`) to bound runtime.
- Pass `sweep: const [phone]` for the `app_shell`, state-surface and overlay matrices (RTL can stay unswept).
- Assert every swept variant differs from its 1.0x counterpart, so a silently skipped render fails the test.
- Fix whatever the new cells reveal: for the nav bar, one-line labels plus shorter tab strings (or `NavigationDestinationLabelBehavior.onlyShowSelected` at >= 1.5x); for the rail, `labelType: NavigationRailLabelType.selected` at large scale; for state/error surfaces, allow the long message to wrap/scroll instead of clipping.

## Acceptance
- [ ] Phone 375px: dark `x1.5`/`x2.0` PNGs exist for `app_shell` and at least one content screen, and each differs from its dark 1.0x counterpart
- [ ] Phone 375px: every empty/loading/error surface and every overlay has a 2.0x `en` PNG; bottom NavigationBar labels stay on one line without ellipsis in en and es at 2.0x (or the layout is changed so they do)
- [ ] Desktop 1200px+: NavigationRail renders at 2.0x without wrapping destination labels (or switches to `NavigationRailLabelType.selected`)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
