# Lesson "unavailable" badge wraps into a tall multi-line pill at large text scale

Status: claimed by codex at 2026-12-12T19:18:58Z
Shard: flows
Screenshots:
- build/screenshots/20261212-143235-c265d57e/lesson_list_es_375x2.0_light.png (375px phone, 2.0x text scale, es)
- build/screenshots/20261212-143235-c265d57e/lesson_list_en_375x2.0_light.png (375px phone, 2.0x text scale, en)
- build/screenshots/20261212-143235-c265d57e/lesson_list_es_375x1.5_light.png (375px phone, 1.5x text scale, es)
- build/screenshots/20261212-143235-c265d57e/lesson_list_es_1200_light.png (1200px desktop, 1.0x, es)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, subtitle Wrap, ~lines 52–70)
- lib/core/widgets/status_badge.dart (StatusBadge, Row + Flexible(Text) without maxLines, ~lines 33–52)

## Current
On the phone golden at 1.0x the unavailable-lesson badge ("Lesson unavailable" / "Lección no disponible") renders as a single-line pill, but the ListTile subtitle is a `Wrap` whose first child is the block count ("0 blocks") and whose second run child is the badge. At 375px the subtitle column is ≈215dp wide; after the block-count text and 8dp spacing, the badge is laid out in ≈147dp of leftover run width. `StatusBadge`'s `Row(mainAxisSize: min)` then passes that leftover width to a `Flexible` `Text` with no `maxLines`, so the localized label wraps inside the pill: 2 lines for "Lesson unavailable" at 2.0x and 3 lines for "Lección no disponible" at 2.0x (already 2 lines in es at 1.5x). The unavailable card therefore grows taller at large text scale, and its height depends on the locale (es taller than en). This is a text-scale/locale interaction, not a fixture artefact.

## Proposed
Give the badge a full-width run instead of the leftover run width: reorder the `Wrap` children so the badge comes first (block count below it), or replace the `Wrap` with a `Column` whose badge is a full-width row. As a safety net, keep the pill single-line (`maxLines: 1` + ellipsis is not ideal because it hides part of the localized label; prefer the layout fix, or shorten the en/es labels). Because `StatusChip`/`_reviewChip` use the same `StatusBadge`, apply the fix in `lesson_list_item.dart` for all three badge usages (unavailable, review, status) and check other `StatusBadge` call sites for the same squeeze. Widget-level change; no screen layout change.

## Acceptance
- [ ] Phone 375px: at 1.0x, 1.5x and 2.0x text scale the unavailable badge label stays on one line for both en and es, and the card height is identical across locales
- [ ] Desktop 1200px+: badge remains single-line and the card layout is unchanged (no regression)
- [ ] Review and lesson-status badges in the same subtitle row do not wrap their labels at 2.0x
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
