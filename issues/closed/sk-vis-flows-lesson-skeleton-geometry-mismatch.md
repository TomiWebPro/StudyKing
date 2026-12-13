# Lesson loading skeleton is 22% taller than the real cards it replaces

Status: claimed by codex at 2026-12-12T19:18:43Z
Shard: flows
Screenshots:
- build/screenshots/20261212-122856-3fadfd55/lessons_loading_en_375_light.png (375px phone, loading)
- build/screenshots/20261212-122856-3fadfd55/lesson_list_en_375_light.png (375px phone, loaded)
- build/screenshots/20261212-122856-3fadfd55/lessons_loading_en_1200_light.png (1200px desktop, loading)
- build/screenshots/20261212-122856-3fadfd55/lesson_list_en_1200_light.png (1200px desktop, loaded)
Source:
- lib/features/lessons/presentation/lesson_list_screen.dart (loading branch, ~lines 126–140)
- lib/core/widgets/loading_indicator.dart (CardListSkeleton, ~lines 54–80)
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (Card margin + two-line ListTile, ~lines 36–38)

## Current
Measured at the 2x render: the loading skeleton draws 176px (88dp) rows with 24px (12dp) gaps starting at y=136 (68dp), while the loaded `LessonListItem` cards are 144px (72dp) tall with 16px (8dp) gaps starting at y=128 (64dp). The loading body also uses `screenPadding` (12dp vertical at xs) instead of the list's `listPadding` (8dp). Six skeleton rows reserve 588dp versus 472dp for six real rows, so the list visibly collapses upward when loading finishes.

## Proposed
Give `CardListSkeleton` `rowHeight`/`spacing` parameters and have the lesson list pass the `LessonListItem` metrics: 72dp rows, `ResponsiveUtils.verticalSpacing(context)` gaps (8dp at xs), and `ResponsiveUtils.listPadding` for the scroll padding. Widget-level change shared by loading_indicator.dart and lesson_list_screen.dart; keep the shimmer and semantics label as-is.

## Acceptance
- [ ] Phone 375px: first skeleton row starts at the same y as the first loaded card, each row is 72dp with an 8dp gap
- [ ] Desktop 1200px+: skeleton rows match the loaded card height/gap at md/lg metrics (no upward jump)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
