# 0-block lesson tile looks playable and opens a misleading "Generating" screen

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/lesson_list_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_1200_light.png (1200px desktop)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, subtitle/trailing/onTap ~lines 39-47)
- lib/features/lessons/presentation/lesson_list_screen.dart (tile onTap -> AppRoutes.lessonDetail, ~lines 191-200)
- lib/features/lessons/presentation/lesson_detail_screen.dart (empty-blocks branch, ~lines 272-301)

## Current

In the flows goldens the second lesson row reads `0 blocks` (`0 bloques` in es) yet it is visually identical to the `1 block` row above it: same filled Card, same leading book icon, same solid `play_arrow` trailing icon and the same active whole-tile tap (confirmed by cropping the row from the 375 PNG). The tap always navigates to `LessonDetailScreen`, whose `lesson.blocks.isEmpty` branch paints `Generating` / `In progress` plus a Retry button - so an empty lesson is presented as if generation were underway, and nothing in the list lets the user tell it apart from a lesson that actually has content.

This is distinct from `sk-vis-flows-lesson-tile-play-affordance` (which is about the play-vs-chevron semantics of every row): here the row's content is empty and the destination is a false "in progress" state.

## Proposed

Widget-level in `LessonListItem`: branch on `lesson.blocks.isEmpty` - keep the tile but replace the trailing play triangle with a muted `Icons.hourglass_empty`, add a neutral `StatusBadge` ("No content yet", new l10n key) to the subtitle Wrap, and make `onTap` either null or open the tutor (the screen already has `_openTutorMode`). Screen-level in `LessonDetailScreen`: give the empty case its own copy ("This lesson has no content yet") with a "Generate with tutor" action instead of reusing the generating/in-progress state.

## Acceptance

- [ ] Phone 375px: the 0-block row is visually distinct (muted trailing icon + status chip), no play triangle, and tapping it does not land on a "Generating / In progress" screen
- [ ] Desktop 1200px+: same treatment; the status chip aligns inside the existing subtitle Wrap without wrapping the row
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
