# Golden fixtures render stock Material theme instead of AppTheme

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_dark.png (1200px desktop, dark)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (widget golden, package default theme)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light_rtl.png (RTL widget golden, package default theme)
Source:
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (themeData, ~line 449; MaterialApp ~line 527)
- test/features/mentor/presentation/mentor_screen_golden_test.dart (themeData, ~line 41)
- test/features/planner/presentation/planner_screen_golden_test.dart (themeData, ~line 49)
- test/features/practice/presentation/screens/practice_screen_golden_test.dart (themeData, ~line 401)
- test/features/teaching/presentation/tutor_screen_golden_test.dart (themeData, ~line 299)
- test/features/lessons/presentation/lesson_list_screen_golden_test.dart (themeData, ~line 120)
- packages/flutter_to_image/lib/src/renderer.dart (renderWidgetToPng wraps in ThemeData.light()/dark(), ~lines 126-131)
- test/features/dashboard/presentation/widgets/daily_activity_heatmap_golden_test.dart (the only fixture that passes AppTheme, ~lines 47-48)
- lib/core/theme/app_theme.dart (AppTheme.lightTheme ~line 218, darkTheme ~line 233, highContrastLightTheme ~line 248, highContrastDarkTheme ~line 341)

## Current
Every screen golden builds its `MaterialApp` with `ThemeData.light()`/`ThemeData.dark()`
(dashboard, mentor, planner, practice, tutor, lesson_list), and every widget golden that
goes through `renderWidgetToPng` is wrapped by the package in its own stock
`ThemeData.light()`/`ThemeData.dark()` (summary_row, dashboard_nav_card incl. RTL). Only the
heatmap fixture passes `AppTheme.lightTheme()/darkTheme()`. The result is that the whole
light/dark matrix in this run is painted with Flutter's baseline Material 3 theme, not the
shipped one: no AppTheme text theme (16sp base instead of Material's 14sp), no
`cardTheme` (surfaceContainerHighest, elevation 0, `AppRadius.md`), no chip/FAB/input/
navigation themes, and dark mode uses Material's default dark scheme instead of the
`#9575CD` seed. Pixel check at 2x DPR on dashboard_screen_es_375_light.png: the two lines
of the checklist paragraph sit 40 image px apart = 20 logical px line height, which is
exactly Material's stock `bodyMedium` (14sp, height 1.43); AppTheme's `bodyMedium` is
16sp x 1.4 = 22.4 logical px (44.8 image px). The "Study" title ink height (~26 logical px)
likewise matches Material `headlineMedium` 28sp rather than AppTheme's 24sp. Theme-
dependent defects such as card margins (see the lesson-card spacing issue), text scaling
and contrast cannot be judged from these PNGs, and the dark matrix gives false confidence.

## Proposed
Fixture-level change in every golden test: import `AppTheme` and build
`MaterialApp(theme: AppTheme.lightTheme(), darkTheme: AppTheme.darkTheme(),
themeMode: theme)` exactly like the heatmap fixture, and for widget-level goldens pass an
explicit `MaterialApp` (or extend `flutter_to_image` with an optional `ThemeData`/
`darkTheme` parameter) instead of relying on the package default. Add
`highContrastLightTheme`/`highContrastDarkTheme` cells if the matrix budget allows, since
the app ships those variants and they are currently never rendered. Re-baseline all
affected goldens and re-run the visual audit on the new PNGs. Scope: system-level
(test infrastructure), not a widget change.

## Acceptance
- [ ] Phone 375px: dashboard, lesson_list, planner, mentor, practice and tutor goldens render with `AppTheme`; no `ThemeData.light()`/`ThemeData.dark()` remains in `test/features/**/*golden_test.dart`
- [ ] Desktop 1200px+: every dark golden differs from its light counterpart (no byte-identical theme pairs, incl. the heatmap) and uses the `#9575CD` dark scheme
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
