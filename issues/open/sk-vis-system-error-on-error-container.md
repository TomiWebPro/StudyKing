# Error banners put `error` on `errorContainer`; nearly invisible in high-contrast themes

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-023701-a2af1f03/mentor_retry_en_375_light.png (375px phone)
- build/screenshots/20261213-023701-a2af1f03/mentor_retry_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-023701-a2af1f03/app_shell_highContrast_en_375_light.png (high-contrast shell, 375px)
- build/screenshots/20261213-023701-a2af1f03/app_shell_highContrast_en_1200_dark.png (high-contrast shell, 1200px dark)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildRetryBanner ~1077, _buildSuggestedActionError ~1032)
- lib/features/teaching/presentation/tutor_screen.dart (_buildRetryBanner ~1156, _buildTimeEndedBanner ~1126)
- lib/features/dashboard/presentation/widgets/absence_banner.dart (fgColor = error on errorContainer ~24-44)
- lib/core/theme/app_theme.dart (highContrastLightTheme ~510, highContrastDarkTheme ~637, switchTheme ~200)
- test/core/theme/app_theme_test.dart (existing contrast test ~51, holds HC themes to a 6:1 bar)

## Current
Several error surfaces paint the foreground in `colorScheme.error` on a
`colorScheme.errorContainer` background (mentor/tutor retry banners, time-ended
banner, absence banner, onboarding key warning, study-plan tab, lesson booking
sheet, adherence banner, profile screen warning). `mentor_retry_en_375_light.png`
contains 91,869 errorContainer pixels with 348 error-colored icon pixels and 887
onErrorContainer text pixels, confirming the mixed pairing in a real golden.
Measured from the real theme code: normal light 4.59:1 and normal dark 5.05:1
(pass, barely), but **high-contrast light is 1.53:1** (`error #600004` on
`errorContainer #98000a`) and **high-contrast dark is 1.46:1** (`error #ffece9`
on `#ffaea4`). In HC mode `error` and `errorContainer` are almost the same
color, so the error icon basically disappears - the opposite of what high
contrast mode is for. `onErrorContainer` on the same backgrounds measures
8.00:1 (HC light) and 11.33:1 (HC dark).

## Proposed
Widget-level fix (all themes, no HC special-casing): wherever `errorContainer`
is the background, use `onErrorContainer` for the icon/label foreground instead
of `error` - `error` is intended on `surface`, `onErrorContainer` on
`errorContainer` (Material semantics; snackbars already do this correctly,
6.70:1 everywhere). Theme-level hardening: if the HC accent red must stay
red-ish, override `errorContainer` in `highContrastLightTheme` /
`highContrastDarkTheme` so `error` on it stays ≥4.5:1 instead of the fromSeed
default. Extend the existing contrast test in app_theme_test.dart to assert
every foreground/errorContainer pair across all four themes.

## Acceptance
- [ ] Phone 375px: error icon/text on every errorContainer banner ≥4.5:1 in light, dark, high-contrast light and high-contrast dark (verify via mentor_retry 375 goldens)
- [ ] Desktop 1200px+: same at 1200px, and app_shell_highContrast goldens unchanged unless the HC palette is intentionally adjusted
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)

## Gate verdict

**BLOCKED.** The 375px and 1200px acceptance items require Mentor retry golden verification in all four themes. At `test/features/mentor/presentation/mentor_screen_golden_test.dart:154–178`, dark and both high-contrast variants stop after widget color assertions. The retry golden at lines 182–188 builds `ThemeMode.light`, and `test/helpers/visual_goldens.dart:157` always writes the light path. The current export contains four `mentor_retry_*.png` files, all light. Add theme-specific retry captures for dark, high-contrast light, and high-contrast dark at both widths. Reuse the retry interaction and color assertions and give each capture a distinct golden path.

The gate's `git add lib test` would stage 179 changed paths, including unrelated changes in `lib/core/data/database_migration.dart` and `lib/core/services/secure_api_key_service.dart`. Prepare the contrast changes and their tests on a checkout containing only this issue's patch before resubmitting to the gate.

Scoped analysis reported `No issues found!` and 782 targeted unit and widget tests passed. The existing Mentor retry goldens passed, and all eight high-contrast app-shell PNGs match the preceding export. The wider visual run finished at `+228 -6`. The six failed renders match the preceding export byte-for-byte, and their local baselines differ. The exact failures from `test/features/visual_states_golden_test.dart` follow.

```text
Golden "test/goldens/practice_error_es_375x2.0_light.png": Pixel test failed, 2.34%, 28056px diff
Golden "test/goldens/practice_error_es_1200_light.png": Pixel test failed, 0.91%, 34816px diff
Golden "test/goldens/planner_error_en_375_light.png": Pixel test failed, 3.27%, 39258px diff
Golden "test/goldens/planner_error_en_1200_light.png": Pixel test failed, 1.07%, 40986px diff
Golden "test/goldens/planner_error_es_375_light.png": Pixel test failed, 2.76%, 33088px diff
Golden "test/goldens/planner_error_es_1200_light.png": Pixel test failed, 0.91%, 34816px diff
#0      LocalFileComparator.compare (package:flutter_test/src/_goldens_io.dart:108:5)
#1      expectVisualGolden.<anonymous closure> (file:///home/tomi/StudyKing/test/helpers/visual_goldens.dart:232:16)
```
