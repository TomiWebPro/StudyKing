# Landscape phone layout is never rendered by any golden

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: system
Screenshots:
- build/screenshots/20261212-035849-9ad3b224/app_shell_en_375_light.png (375px portrait phone; the only phone orientation ever rendered)
- build/screenshots/20261212-035849-9ad3b224/dashboard_screen_en_375_light.png (375px portrait phone)
- build/screenshots/20261212-035849-9ad3b224/dashboard_screen_en_768_light.png (768px tablet portrait; nearest wide-but-short reference)
Source:
- test/helpers/visual_goldens.dart (`const phone = Size(375, 800);` ~line 15, `const desktop = Size(1200, 800);` ~line 16)
- lib/main.dart (StudyKingShell picks the layout from width only: `isWideScreen = ResponsiveUtils.breakpointOf(context).isTablet` ~line 896; NavigationBar ~line 930)
- lib/features/teaching/presentation/widgets/slides_presentation_widget.dart (orientation lock includes landscapeLeft/landscapeRight ~lines 54-57)

## Current
Every full-screen phone PNG in the run is 750x1600 device px (375x800 logical), portrait; no PNG anywhere is a landscape phone (e.g. 800x375). Width-only breakpoints mean a landscape phone at 800dp still gets the 5-destination bottom NavigationBar plus the screen AppBar, leaving roughly 375 - 80 - 56 = 239dp of body height (far less at 2.0x text scale), and the shell is only ever seen at 375 and 1200 width. Landscape is a shipped state - the slides presentation widget explicitly allows landscapeLeft/landscapeRight - yet no golden exercises the shortest layout, where vertical overflow, clipped dialogs and unreachable controls are most likely.

## Proposed
Test-matrix change (test-only):
- Add `const phoneLandscape = Size(800, 375);` in `test/helpers/visual_goldens.dart`.
- Render `app_shell` and one content-heavy screen (dashboard) at 800x375 in en and es, light; add en dark and en 2.0x to bound matrix growth.
- Assert the cells render without RenderFlex overflow and that every bottom-bar destination is still hit-testable (after the masked-overflow issue is fixed, so overflow actually fails the test).
- Record the new baselines and fix any layout defects they expose (e.g. bar/appbar eating the viewport at 2.0x).

## Acceptance
- [ ] Phone landscape 800x375: `app_shell` and `dashboard_screen` golden cells exist in en and es, light (plus en dark and en 2.0x)
- [ ] No RenderFlex overflow in those cells; every bottom NavigationBar destination stays reachable and its label readable
- [ ] Desktop 1200px+: unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
