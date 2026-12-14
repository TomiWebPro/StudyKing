# Lesson block-count meta out-weighs the lesson title

Status: open
Shard: flows
Screenshots:
- build/screenshots/20261214-042857-366f0b30/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261214-042857-366f0b30/lesson_list_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-042857-366f0b30/lesson_list_es_375_light.png (375px phone, es)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, textStyle ~lines 33-36, used ~lines 91-94)
- lib/core/theme/app_theme.dart (textTheme titleSmall ~lines 49-53, labelLarge ~lines 69-73)

## Current

On every lesson row the block count ("1 block" / "0 bloques") is rendered with
`labelLarge` (14sp) forced to `FontWeight.w600` in `onSurface` - the same weight
and ink as the lesson title, which is `titleSmall` (17sp, `AppWeight.title` =
w600, `onSurface`). The only difference between title and meta is 3sp of size
(82%), so in both the 375 and 1200 PNGs the count line reads almost as
prominently as the lesson name. It also out-weighs the status chip next to it
(`StatusBadge` uses `labelSmall`, 11sp w500) and, on the 0-block row, competes
with the "No content yet" badge. When the lesson is unavailable the meta turns
`onSurfaceVariant`, which shows the intended caption role - but only in that
state.

## Proposed

Widget-level change in `LessonListItem`: demote the block count to a caption
role instead of a bold label - e.g. `labelMedium` (12sp w500) or `bodySmall`
(13sp w400) with `onSurfaceVariant` (keep the existing `muted` colour for
unavailable rows). This keeps the count readable while restoring
title > meta > chip hierarchy. Do not change the title style, the badge
styling or the row height.

## Acceptance

- [ ] Phone 375px: in en and es, light and dark, the block-count line renders visually below the lesson title (smaller size, lighter weight, muted ink) and does not compete with the status/review badges
- [ ] Desktop 1200px+: same hierarchy; block-count text keeps >=4.5:1 contrast against the card in both themes
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
