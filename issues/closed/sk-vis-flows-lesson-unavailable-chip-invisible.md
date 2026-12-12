# Lesson-unavailable status badge is invisible on lesson cards (same fill as card)

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: flows
Screenshots:
- build/screenshots/20261212-030939-96829e7e/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261212-030939-96829e7e/lesson_list_es_375_light.png (375px phone, es)
- build/screenshots/20261212-030939-96829e7e/lesson_list_en_768_dark.png (768px tablet, dark)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem subtitle Wrap, ~line 47)
- lib/core/widgets/status_badge.dart (StatusBadge.build, ~lines 23-27)
- lib/core/theme/app_theme.dart (CardThemeData color, ~lines 152-159, 348-355, 474-481)

## Current
On the 0-block lesson card, the "Lesson unavailable" / "Lección no disponible" badge renders as bare label text with no visible pill. `StatusBadge` defaults its background to `colorScheme.surfaceContainerHighest`, and every `CardThemeData` in `AppTheme` sets the Card color to that exact same `surfaceContainerHighest`: the badge fill is pixel-identical to the card behind it. The neighbouring "In Progress" / "Not Started" chips pass an explicit tinted background, so only the unavailable badge disappears (measured on the 375px PNG: the pixels between the badge glyphs match the card fill exactly, light and dark).

## Proposed
Widget-level: when no `background` is supplied, derive a contrasting fill instead of reusing the card colour - e.g. `background: color.withValues(alpha: 0.12)` (where `color` is `foreground ?? onSurfaceVariant`), or `surfaceContainerLow` with an outline. Alternatively pass an explicit tinted background for the unavailable badge from `LessonListItem`, matching the 0.1-0.15 alpha pattern used by the other two status chips. Do not change the Card colour.

## Acceptance
- [ ] Phone 375px: in en and es, the "Lesson unavailable" badge on a 0-block lesson has a visible pill boundary against the card in light and dark themes; the label still meets ≥4.5:1 contrast on the pill
- [ ] Desktop 1200px+: same treatment; the other status chips ("In Progress", "Not Started") and the review chip are unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
