# 0-block lesson row mixes disabled and full-strength styling

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: flows
Screenshots:
- build/screenshots/20261212-045618-3db98952/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261212-045618-3db98952/lesson_list_en_375_dark.png (375px phone, dark)
- build/screenshots/20261212-045618-3db98952/lesson_list_es_375_light.png (375px phone, es)
- build/screenshots/20261212-045618-3db98952/lesson_list_en_1200_dark.png (1200px desktop, dark)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem: `enabled` ~line 34, `StatusBadge` ~lines 46-47, `_statusIcon` ~lines 60-70)
- lib/core/widgets/status_badge.dart (StatusBadge default foreground/background ~lines 23-27)

## Current

The unavailable (0-block) lesson is rendered with `ListTile(enabled: false)`, so its
title, "0 blocks" subtitle and trailing hourglass drop to the 38% `onSurface` disabled
colour: measured on `lesson_list_en_375_light.png`, card 2 (rows y288-431 @2x) has ink
`(154,149,156)` on card `(231,224,232)` = **2.27:1**; in dark `(122,117,124)` on
`(55,52,58)` = **2.72:1**.

Two elements in the same row stay at full strength:
- the leading book icon is still `colorScheme.primary` - measured `(104,84,142)` light
  and `(212,187,252)` dark (7.2:1), the brightest element of the disabled row, so the
  row still reads as active;
- the "No content yet" badge label keeps full `onSurfaceVariant` `(73,69,78)` =
  **7.2:1** on the card.

So inside one row the least important label has ~3x the contrast of the lesson title,
and the leading icon contradicts the disabled state. This is distinct from
`sk-vis-flows-lesson-unavailable-chip-invisible` (the badge *fill* equals the card
fill) and `sk-vis-flows-lesson-zero-blocks-playable` (the tap target): here the issue
is the colour system of the row itself.

## Proposed

Widget-level in `LessonListItem`: when `lesson.blocks.isEmpty`, drive every colour from
one muted palette instead of relying on `ListTile`'s disabled tint. E.g.
`final muted = cs.onSurfaceVariant;` and pass it to `RowLeading.icon`, the trailing
icon and `StatusBadge(foreground: muted, background: muted.withValues(alpha: 0.12))`,
keeping the title at `onSurfaceVariant` (>=4.5:1) rather than the 38% disabled colour.
If the row must stay disabled-looking, mute the leading icon too - but do not leave the
title as the lowest-contrast element. Do not change the Card fill.

## Acceptance

- [ ] Phone 375px: in en and es, light and dark, the 0-block row's leading icon, title, subtitle, badge and trailing icon come from one muted palette; the title is >=4.5:1 against the card and no row element out-contrasts it by more than 2x
- [ ] Desktop 1200px+: same treatment at 1200 in light and dark; the 1-block row is unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
