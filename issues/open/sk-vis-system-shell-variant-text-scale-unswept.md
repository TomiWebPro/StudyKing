# app_shell a11y variants never render at large text: highContrast/boldText/largeTargets/settings are 1x-only

Status: open
Shard: system
Screenshots:
- build/screenshots/20261214-024728-38ea246c/app_shell_highContrast_en_375_light.png (375px phone, high contrast, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/app_shell_highContrast_es_1200_dark.png (1200px desktop, es, high contrast, dark, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/app_shell_boldText_es_375_dark.png (375px phone, es, bold text, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/app_shell_largeTargets_en_1200_light.png (1200px desktop, large targets, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/app_shell_settings_en_375_light.png (375px phone, settings list, 1.0x only)
- build/screenshots/20261214-024728-38ea246c/app_shell_en_375x2.0_light.png (375px phone, baseline shell swept at 2.0x - the variants above are not)
Source:
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (variant loop `sweep: const []`, ~lines 681-699)
- test/helpers/visual_goldens.dart (visualMatrix sweep loop, ~lines 102-115; default `sweep = [phone, desktop]`, ~line 51)
- lib/main.dart (NavigationBar text clamp `maxScaleFactor: 1.35` ~line 905; NavigationRail label width `.scale(96).clamp(96, 156)` ~line 882)

## Current
Each of the four app_shell variant matrices exports exactly 8 PNGs (en/es x 375/1200 x light/dark), all at 1.0x text: highContrast, boldText, largeTargets and settings are rendered with `sweep: const []`. The baseline `app_shell` matrix is swept at 1.5x and 2.0x on 375, 800 and 1200, so only the plain shell is tested with large text. These four variants are the accessibility configurations themselves - boldText widens every label, largeTargets grows the NavigationBar/NavigationRail destinations, highContrast changes every color pair - and their combination with 2.0x text is exactly where the shell chrome's clamps (nav bar capped at 1.35x, rail label capped at 156dp) can hide text or overflow. No such cell is ever rendered.

## Proposed
Test-matrix change only:
- In the variant loop, pass `sweep: const [phone]` so each variant gains en/es x light/dark 2.0x cells (4 variants x 2 locales x 2 modes = 16 new PNGs); keep 1200 at 1x to bound growth.
- Keep the settings route in the loop; at 2.0x the switch rows and long section labels are the risky part.
- If a cell overflows or truncates, fix the shell/settings chrome rather than dropping the cell.

## Acceptance
- [ ] Phone 375px: `app_shell_{highContrast,boldText,largeTargets,settings}_{en,es}_375x2.0_{light,dark}.png` exist and render without RenderFlex overflow; every navigation destination label stays readable and hit-testable
- [ ] Desktop 1200px+: existing 1x variant cells are unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
