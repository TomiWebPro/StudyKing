# Lesson tile shows a play icon but opens the detail reader
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/lesson_list_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_1920_light.png (1920px desktop)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem `trailing`, ~line 46)
- lib/features/lessons/presentation/lesson_list_screen.dart (`onTap` → `AppRoutes.lessonDetail`, ~lines 191-200)
- lib/features/lessons/presentation/topic_list_screen.dart (sibling navigation row uses `chevron_right`/`chevron_left`, ~line 87)

## Current

Every lesson row ends with a solid `Icons.play_arrow` triangle. The triangle reads
as "start / play this lesson", but the whole tile (there is no separate button)
navigates to `LessonDetailScreen`, which is a reading screen of lesson blocks
with prev/next chevrons, not a player. The parent topic list uses a
`chevron_right` (RTL-aware) for the exact same "drill into detail" navigation,
so the same gesture is signalled two different ways one level apart. In a row
that also has a leading status icon, the play triangle adds a second,
contradictory iconography.

## Proposed

Replace the trailing play triangle with the navigation chevron used by
`topic_list_screen`, mirroring for RTL:

```dart
trailing: Icon(
  Directionality.of(context) == TextDirection.rtl
      ? Icons.chevron_left
      : Icons.chevron_right,
),
```

If starting the lesson from the list is actually desired, keep the triangle but
make it a real `IconButton` (tooltip `startAiTutoring`, 48px target) that opens
the tutor for this lesson, and leave tile tap → detail. Do not keep a decorative
play icon on a row whose only action is navigation. Scope: widget-level
(`LessonListItem`).

## Acceptance

- [ ] Phone 375px: lesson rows show a chevron (left in RTL), not a play triangle; tap still opens the lesson detail
- [ ] Desktop 1200px+: same trailing affordance, vertically aligned with the tile title
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
