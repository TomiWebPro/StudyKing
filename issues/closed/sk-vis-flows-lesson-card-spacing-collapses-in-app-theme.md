# Lesson cards lose their vertical gap under the app theme

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z (took over from codex-vis-fixes, stale)
Shard: flows
Screenshots:
- build/screenshots/20261211-073342-284d9552/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/lesson_list_es_375_light.png (375px phone, es)
- build/screenshots/20261211-073342-284d9552/lesson_list_en_1200_light.png (1200px desktop)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem `Card.margin`, ~lines 27–32)
- lib/core/theme/app_theme.dart (CardThemeData `margin: EdgeInsets.zero`, ~lines 48–50)

## Current
The PNGs show a small (~4px) gap between lesson cards, but that gap comes from the golden test rendering with stock `ThemeData`, not from the app theme. The shipped theme sets `CardThemeData(margin: EdgeInsets.zero)`, so `resolvedMargin?.bottom ?? 8` resolves to `0` (the `??` only applies when margin is null, not when it is zero) and consecutive lesson cards render flush, with their rounded corners touching.

## Proposed
Stop deriving the list gap from the card theme: use a fixed `EdgeInsets.only(bottom: 8)` (or `final bottom = resolvedMargin?.bottom ?? 0; margin: EdgeInsets.only(bottom: bottom > 0 ? bottom : 8)`). Widget-level change in `lesson_list_item.dart`. Also worth rendering these goldens with `AppTheme.lightTheme()/darkTheme()` so the fixture stops masking theme-dependent spacing.

## Acceptance
- [ ] Phone 375px: lesson cards have an 8px vertical gap in en and es
- [ ] Desktop 1200px+: same gap, no clipping of the rounded corners
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
