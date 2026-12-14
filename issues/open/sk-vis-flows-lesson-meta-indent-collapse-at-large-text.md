# Lesson meta line drops its title indent at 1.5x/2.0x text scale on phones

Status: open
Shard: flows
Screenshots:
- build/screenshots/20261214-020428-ce4b800a/lesson_list_en_375_light.png (375px phone, 1.0x reference)
- build/screenshots/20261214-020428-ce4b800a/lesson_list_en_375x1.5_light.png (375px phone, 1.5x text scale)
- build/screenshots/20261214-020428-ce4b800a/lesson_list_en_375x2.0_light.png (375px phone, 2.0x text scale)
- build/screenshots/20261214-020428-ce4b800a/lesson_list_es_375x2.0_light.png (375px phone, es, 2.0x text scale)
- build/screenshots/20261214-020428-ce4b800a/lesson_list_es_1200x2.0_light.png (1200px desktop, es, 2.0x text scale)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem.build, `fullWidthDetails` ~lines 37-39; details `Padding` ~lines 82-85)
- lib/core/widgets/status_badge.dart (StatusBadge, Row + Flexible(Text), ~lines 33-52)

## Current
At 1.0x the lesson meta line ("1 block" / "1 bloque", plus any status or
unavailable badge) starts at x≈69px, exactly under the lesson title text. At
1.5x and 2.0x on a 375px phone the same line starts at x≈30px: that is the
title column's left edge, left of the title (~68px) and directly under the
24dp leading book icon (~32px). The card therefore reads ragged - title
indented, metadata outdented - while the same 2.0x scale on a 1200px desktop
keeps the line aligned with the title (x≈145px).

The cause is `fullWidthDetails` in `LessonListItem.build`: when the width is
`isXs` and `MediaQuery.textScalerOf(context).scale(14) > 18` (i.e. 1.5x and
2.0x), the details `Padding` switches from
`EdgeInsetsDirectional.only(start: 40, end: 40)` to `EdgeInsets.only(top: 4)`.
That was presumably meant to stop the unavailable badge being squeezed at
large text, but it removes the indent from the whole meta line (block count,
review chip, status chip) instead of just giving the badge a full-width run.
The desktop goldens keep the indent because `isXs` is false there, so the same
text scale renders differently by width. Measured in en and es, light theme;
not a fixture artefact.

## Proposed
Widget-level change in `lesson_list_item.dart`: keep the 40dp start indent for
the meta line at every text scale so it continues to align with the title.
To preserve the badge breathing room that `fullWidthDetails` was added for,
lay the meta contents out so the badge can take its own full-width run inside
the indented column (e.g. a `Column` with the block count and the badge on
separate rows, or a `Wrap` whose badge child is allowed to wrap to the next
run) instead of outdenting the entire line. If the switch must remain
width-dependent, compute it from measured intrinsic widths rather than the
hardcoded `scale(14) > 18`. No colour or typography changes; the 1200px+
layout should stay as-is.

## Acceptance
- [ ] Phone 375px at 1.0x, 1.5x and 2.0x (en + es, light + dark): the block-count text and every status badge share the lesson title's left edge (40dp start indent), and no badge label wraps inside its pill or clips
- [ ] Desktop 1200px+ at 1.0x and 2.0x: layout unchanged (meta line stays aligned with the title)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
