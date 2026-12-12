# Card metadata text uses hardcoded 10-12px sizes outside the TextTheme scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone; card labels and checklist meta)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone; practice mode card meta)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone; roadmap card meta)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_375_light.png (375px phone, es)
Source:
- lib/features/dashboard/presentation/widgets/mastery_progress_card.dart (`fontSize: 16` ~line 268, `fontSize: 11` ~line 275)
- lib/features/dashboard/presentation/widgets/topic_breakdown_card.dart (`fontSize: 11` ~lines 182, 189)
- lib/features/dashboard/presentation/widgets/syllabus_breakdown_card.dart (`fontSize: 11` ~line 153)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (`fontSize: 10` ~line 271)
- lib/features/dashboard/presentation/widgets/export_section.dart (`fontSize: 12` ~lines 89, 100, 112, 124)
- lib/features/practice/presentation/widgets/practice_mode_card.dart (`fontSize: 12` ~line 106)
- lib/features/planner/presentation/widgets/roadmap_card.dart (`fontSize: 12` ~line 74)
- lib/core/theme/app_theme.dart (`createTextTheme(double fontSize)`, label/body roles built from the global font size)

## Current
Eleven `TextStyle(fontSize: ...)` literals in golden-rendered widgets bypass the `TextTheme` entirely: 10 and 11px in dashboard card labels, 12px in practice-mode and roadmap meta, 16px for a mastery value. `AppTheme.createTextTheme` is parameterized by a global `fontSize` (used by the high-contrast/large-text themes), so these literals are the only text on those cards that does not follow the app's font-size setting; at 375 they are also 1-3px below every label role the theme defines. Because the same "small meta label" role is 10, 11 and 12px in three different cards, the visual hierarchy between a card title and its metadata changes from card to card.

## Proposed
Widget-level: replace every literal with the nearest `TextTheme` role (`labelSmall` for 10-11px meta, `labelMedium` for 12px meta, `titleMedium`/`titleLarge` for the 16px mastery value), using `copyWith` only for weight/color. If the scale genuinely lacks a micro-label, add one documented role to `AppTheme.createTextTheme` instead of a literal. No layout change intended; verify the slightly larger label sizes do not overflow in `es`.

## Acceptance
- [ ] Phone 375px: no `fontSize:` literal remains in the listed dashboard/practice/planner widgets; card title vs metadata hierarchy is identical across the mastery, topic, syllabus, export, practice-mode and roadmap cards in `en` and `es`
- [ ] Desktop 1200px+ and under a larger global font size: the meta labels grow with the theme (they no longer stay at 10-12px)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
