# Guideline checks (tap targets, labels, contrast) never run on the a11y variants, dark theme or 2x text

Status: claimed by sk-vis-build at 2026-12-14T04:25:43Z
Shard: system
Screenshots:
- build/screenshots/20261213-024214-88de2320/app_shell_en_375_light.png (375px phone, baseline only)
- build/screenshots/20261213-024214-88de2320/app_shell_highContrast_en_375_dark.png (375px phone, high contrast, dark)
- build/screenshots/20261213-024214-88de2320/app_shell_boldText_es_375_light.png (375px phone, bold text, es)
- build/screenshots/20261213-024214-88de2320/app_shell_largeTargets_en_1200_light.png (1200px desktop, large targets)
- build/screenshots/20261213-024214-88de2320/app_shell_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261213-024214-88de2320/app_shell_es_1200x2.0_light.png (1200px desktop, 2.0x text, es)
Source:
- test/helpers/visual_goldens.dart (visualMatrix accessibility block, ~lines 54-87; `build(locale, ThemeMode.light, 1)` ~line 71)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (a11y variant matrices `app_shell_highContrast/boldText/largeTargets`, ~lines 640-658)
- lib/main.dart (StudyKingShell: NavigationBar labelBehavior ~line 934, NavigationRail label width ~lines 898-917)

## Current
The guideline assertions added to `visualMatrix` (`androidTapTargetGuideline`, `iOSTapTargetGuideline`, `labeledTapTargetGuideline`, `textContrastGuideline`) always build `build(locale, ThemeMode.light, 1)` and only for six hardcoded screen names - `app_shell` is not one of them. So although this run renders 24 accessibility-variant PNGs (`app_shell_highContrast_*`, `app_shell_boldText_*`, `app_shell_largeTargets_*`) plus hundreds of dark and `x1.5`/`x2.0` cells, none of them is ever checked against a guideline. Those are precisely the configurations that change the metrics the guidelines measure: high contrast replaces the whole colour scheme, bold text widens every label, large targets changes minimum sizes, and at 2x the phone bar switches to `onlyShowSelected` while its labels are clamped to 1.35x (main.dart:929-936) and the rail's 96dp label column is clamped at 156dp (main.dart:905-907). A regression in any of those variants would only be caught by a human looking at the PNG.

## Proposed
Test-level change, no production UI change required by itself:
- In `visualMatrix`, loop the accessibility block over `for (final mode in [ThemeMode.light, ThemeMode.dark]) for (final scale in [1.0, 2.0])` (phone only for 2.0 to bound runtime) instead of the single light 1x build, and add `app_shell` to the checked names.
- Add one guideline test for the three a11y variants (highContrast, boldText, largeTargets) at 375px light+dark, reusing the existing `_buildDashboardApp(variant: ...)` builder.
- Keep the existing desktop cells; add a 1200px 2x rail cell to the checked set.
- Fix any failure in production code; do not add an allowlist entry without a linked open issue.

## Acceptance
- [ ] Phone 375px: guideline checks run for `app_shell` and the six existing screens at 1x and 2x, light and dark, en and es
- [ ] Phone 375px: `highContrast`, `boldText` and `largeTargets` app_shell variants are each guideline-checked (at minimum tap target, labeled target and contrast)
- [ ] Desktop 1200px+: the rail at 2x passes tap-target and labeled-target checks in en and es
- [ ] Any failure found is fixed in production code (no allowlist without a linked open issue)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
