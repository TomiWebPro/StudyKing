# Vertical card rhythm and screen gutters don't share a spacing scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-093258-cc0b33e4/dashboard_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-093258-cc0b33e4/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-093258-cc0b33e4/lesson_list_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-093258-cc0b33e4/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-093258-cc0b33e4/tutor_screen_en_375_light.png (375px phone)
Source:
- lib/core/utils/responsive.dart (screenPadding 12/16/24/32, ~lines 30-42; cardPadding 12/16/20/24, ~lines 58-70; horizontalSpacing 8/12/16/20, ~lines 86-98; verticalSpacing 8/12/16/20, ~lines 100-112)
- lib/features/dashboard/presentation/dashboard_screen.dart (section gaps via verticalSpacing, ~line 165 and ~lines 180-189)
- lib/features/practice/presentation/screens/practice_screen.dart (fixed 8 between cards, 2× verticalSpacing between groups, ~lines 1270-1289)
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (Card margin from theme, ~lines 27-32)
- lib/features/teaching/presentation/widgets/lesson_progress_bar.dart (header uses cardPadding, ~line 35)
- lib/features/teaching/presentation/tutor_screen.dart (phase indicator 16, ~line 1089; composer uses screenPadding, ~line 1109)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (horizontalSpacing, ~lines 39-40)

## Current
There is no shared vertical rhythm for card stacks. At 1200px the dashboard separates cards by `verticalSpacing` (20), practice uses a fixed `SizedBox(height: 8)` between summary/activity/mode sections and `verticalSpacing * 2` (40) between groups, and the lesson list gets 0px because `CardTheme.margin` is `EdgeInsets.zero` (the `?? 8` fallback in `LessonListItem` never applies); planner cards add their own 8px bottom margins. Horizontal insets are equally fragmented on the tutor screen: the progress header uses `cardPadding` (24), the phase indicator a fixed 16, chat bubbles `horizontalSpacing` (20) and the composer `screenPadding` (32), producing a visibly ragged left edge. On phone the same four sections use 12/16/8/12.

## Proposed
Define one spacing scale (e.g. `AppSpacing`: 4, 8, 12, 16, 24, 32) and apply it consistently: screen gutter = `screenPadding` for every full-width section on a screen; inter-card gap = `verticalSpacing`; group gap = 2× `verticalSpacing`. Fix the tutor screen so progress header, phase chip, chat bubbles and composer share the same outer inset (with a documented smaller inset only for bubbles), make `LessonListItem` use an explicit `verticalSpacing` separator instead of the theme-margin fallback, and replace practice's fixed 8s with the same token. Widget-level plus screen-level scope.

## Acceptance
- [ ] Phone 375px: tutor progress header, phase chip, chat bubbles and composer share one left edge; card stacks on dashboard/practice/lessons use one gap value.
- [ ] Desktop 1200px+: same at the desktop token values (32px gutter / 20px card gap or the chosen scale); dashboard, practice, lesson list and planner agree.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
