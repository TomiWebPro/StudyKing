# Golden baselines render Ahem blocks while the exported audit PNGs render Roboto

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone - Roboto/MaterialIcons)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone - Roboto/MaterialIcons)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_dark.png (1200px desktop, dark - Roboto/MaterialIcons)
- test/goldens/dashboard_nav_card_en_375_light.png (the baseline `flutter test` actually compares - Ahem blocks)
Source:
- test/helpers/visual_goldens.dart (loadScreenshotFonts: `if (!exportingScreenshots) return;` ~lines 24-39)
- test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart (setUpAll(loadScreenshotFonts) ~line 18)
- test/goldens/.gitignore (baselines are local, untracked artifacts)
- docs/development/visual-testing.md (~lines 923-945: exports "load Roboto and Material Icons"; they "leave test/goldens/ available for the usual baseline comparisons")

## Current
Every golden test registers `setUpAll(loadScreenshotFonts)`, but the helper
returns immediately unless STUDYKING_SCREENSHOT_OUTPUT is set (export mode).
In a normal `flutter test` run no fonts are loaded, so the baselines under
`test/goldens/` are rendered with Flutter's default Ahem test font (every glyph
a solid 1em square) and without MaterialIcons, while the PNGs the visual relay
audits are rendered with Roboto and MaterialIcons. Measured on the same golden
path: `dashboard_nav_card_en_375_light.png` (750x240) has 91 unique colors as a
baseline vs 399 as an export; mentor_screen 480 vs 1698; dashboard dark 377 vs
1210. Sampling the nav-card title as ASCII shows solid rectangles in the
baseline and letterforms in the export. Ahem is roughly twice as wide as
Roboto, so wrapping, truncation and overflow encoded in the baselines are not
what the audit images show: a layout that passes with Ahem can overflow in the
reviewed Roboto PNG and vice versa. The docs imply the two artifacts are
interchangeable; they are not.

## Proposed
Harness-level fix (test/helpers/visual_goldens.dart):
- Load the same fonts in both modes: remove the `exportingScreenshots` early
  return, or move font loading into `test/flutter_test_config.dart` so every
  golden test gets identical text metrics.
- Regenerate all baselines with `flutter test --update-goldens` afterwards and
  re-run the comparison suite.
- If font loading is too slow for regular runs, keep it single-sourced and
  document that baselines and exports must be generated with the same fonts;
  never compare a fontless baseline against a fonted export.

## Acceptance
- [ ] Phone 375px: a baseline PNG and the exported PNG for the same golden path render the same glyph shapes (no Ahem blocks, icons are real glyphs)
- [ ] Desktop 1200px+: same for the 1200 width variants
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
