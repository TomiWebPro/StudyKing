# Text-scale sweep only renders `en`, and the dashboard screen is never swept at all

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375x2.0_light.png (375px phone, en, 2.0x text)
- build/screenshots/20261211-114052-2ae33312/lesson_list_es_375_light.png (375px phone, es, 1.0x only — no es 2.0x file exists)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone; no 2.0x dashboard file exists)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_es_375_light.png (375px phone, es, 1.0x only)
- build/screenshots/20261211-114052-2ae33312/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
Source:
- test/features/lessons/presentation/lesson_list_screen_golden_test.dart (text-scale sweep hardcodes `Locale('en')`, ~line 209-222)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (`_buildDashboardApp(textScale:)` ~line 446 is never called with a non-1.0 value; only the locale x width x theme matrix is tested, ~line 557-601)
- test/helpers/visual_goldens.dart (golden path/naming helpers used by every screen test)

## Current
The export contains 24 `en` text-scale PNGs (`*x1.0/x1.5/x2.0*`) and zero `es` ones, and zero `dashboard_screen_*x2.0*` files. Every text-scale sweep that exists (`lesson_list`, `dashboard_nav_card`, `summary_row`, `daily_activity_heatmap`, `mentor`, `planner`, `practice`, `tutor`) renders English only, while the regular matrix does render `es`. This is exactly the combination with the highest overflow risk: Spanish labels run longer than English, and 2.0x is where rows/tabs/titles run out of width. The run already shows an `es`-specific clip at 1.0x in the planner tab row, so the longer strings are known to be the fragile part. The dashboard screen's builder already exposes a `textScale` parameter, but no test ever exercises it, so the app's primary landing page has no large-text coverage at all.

## Proposed
System-level (test matrix), no UI change required by itself:
- In each golden test that already sweeps text scale, loop over `[Locale('en'), Locale('es')]` for `[1.0, 1.5, 2.0]` instead of hardcoding `en`.
- Add a 375px text-scale sweep (`1.0/1.5/2.0`, `en` + `es`, light) to `dashboard_screen_golden_test.dart` using the existing `textScale` argument of `_buildDashboardApp`.
- Record the new baselines; fix any overflow/clipping the new `es` 2.0x cells reveal (the `es` cells are the ones expected to fail first).

## Acceptance
- [ ] Phone 375px: `es` text-scale PNGs exist for every widget/screen that has `en` ones, and `dashboard_screen_*x2.0*` exists
- [ ] Desktop 1200px+: existing `en` text-scale goldens still match after the loop refactor
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
