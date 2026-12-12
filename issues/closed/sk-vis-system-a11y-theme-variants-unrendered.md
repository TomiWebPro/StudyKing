# High-contrast, large-touch-target and bold-text modes are shipped settings but never rendered

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: system
Screenshots:
- build/screenshots/20261212-031440-2cb4e765/app_shell_en_375_light.png (375px phone, default theme only)
- build/screenshots/20261212-031440-2cb4e765/app_shell_en_375_dark.png (375px phone, dark theme only)
- build/screenshots/20261212-031440-2cb4e765/dashboard_screen_es_375_light.png (375px phone, es, default theme only)
- build/screenshots/20261212-031440-2cb4e765/planner_screen_en_1200_light.png (1200px desktop, default theme only)
Source:
- lib/main.dart (root MaterialApp: `useHighContrast` ~line 527, theme/darkTheme selection ~lines 567-584, `boldText`/`disableAnimations` MediaQuery override ~lines 519-548)
- lib/core/theme/app_theme.dart (highContrastLightTheme ~line 328, highContrastDarkTheme ~line 454, `largeTouchTargets` minimum sizes ~lines 87-88, 172-211, 434-436)
- lib/features/settings/presentation/settings_screen.dart (Bold Text toggle ~line 201, High Contrast toggle ~line 211, Large Touch Targets toggle ~line 217)
- test/helpers/visual_goldens.dart (visualApp hardcodes `AppTheme.lightTheme()`/`darkTheme()` with no arguments, ~lines 19-36)

## Current
The app exposes three display-accessibility modes that change the whole rendered surface: High Contrast (system `MediaQuery.highContrastOf` OR the in-app toggle -> a `ColorScheme.fromSeed(contrastLevel: 1.0)` theme with different role colors and 2px borders/dividers), Large Touch Targets (48dp minimum on buttons/chips), and Bold Text (`MediaQuery.boldText` makes every `Text` bold). The entire 477-PNG matrix in this run renders only `AppTheme.lightTheme()`/`darkTheme()` at their defaults: `visualApp` passes no `fontSize`, no `largeTouchTargets`, never uses the high-contrast themes, and never sets `boldText` or platform `highContrast` in the MediaQuery. Zero filenames in the run contain high-contrast or large-target variants, and the Settings screen that toggles them (plus Focus Mode) has no golden at all. A regression such as a low-contrast-on-high-contrast pair, a clipped label once text is bold, or a layout broken by 48dp buttons would be invisible to every test in the suite.

## Proposed
Extend `test/helpers/visual_goldens.dart` with an accessibility variant axis (system-level, test-only):
- `visualApp(...)` gains an `AppVisualVariant` parameter: `default`, `highContrast` (pass `AppTheme.highContrastLightTheme()/highContrastDarkTheme()`), `largeTargets` (`largeTouchTargets: true`), `boldText` (wrap MediaQuery with `boldText: true`), and optionally `highContrastLarge` combined.
- Add at least a phone 375 sweep in `en` and `es`, light+dark, for `app_shell` and one content-heavy screen (dashboard or planner); desktop 1200 for high contrast only.
- Assert the variant actually changes pixels (e.g. high-contrast PNG != default PNG) so the fixture cannot silently fall back to the default theme again.
- Optionally add a widget test asserting every themed button's height is >= 48 logical px when `largeTouchTargets` is on.

## Acceptance
- [ ] Phone 375px: high-contrast (light+dark), large-target and bold-text PNGs exist for app_shell in en and es, and each differs from its default-theme counterpart
- [ ] Desktop 1200px+: high-contrast light+dark render without overflow or clipped labels
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
