# Lesson tile icons hug the tile top instead of the first title line

Status: claimed by codex at 2026-12-12T19:18:53Z
Shard: flows
Screenshots:
- build/screenshots/20261212-152230-40c12c96/lesson_list_en_375_light.png (375px phone, 1.0x)
- build/screenshots/20261212-152230-40c12c96/lesson_list_en_375x1.5_light.png (375px phone, 1.5x)
- build/screenshots/20261212-152230-40c12c96/lesson_list_en_375x2.0_light.png (375px phone, 2.0x)
- build/screenshots/20261212-152230-40c12c96/lesson_list_en_1200_light.png (1200px desktop)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, ListTile `titleAlignment: ListTileTitleAlignment.top`, ~line 39)

## Current
`ListTileTitleAlignment.top` places leading/trailing at `minVerticalPadding` (4dp) below the tile top (see Flutter `list_tile.dart` `_yOffsetFor`: `top => listTile.minVerticalPadding`) while the title block is centred in the growing tile. Measured from the PNGs: on the 61dp card at 375/1.0x the leading book icon ink spans y4.5-24dp while the first title line spans y13.5-29dp (icon centre 7dp above the line centre); on the 136dp card at 2.0x the icon is still y4.5-24dp while line 1 is y12-37.5dp (10.5dp above). The trailing chevron shares the icon's top alignment. This is the residual of the closed issue `sk-vis-flows-lesson-tile-icon-centered-at-large-text-scale`: icons no longer centre on line 2, but they now hug the tile top at every scale instead of sharing line 1's centre.

## Proposed
Align leading/trailing with the first title line rather than the tile top. Options, in order of preference: `titleAlignment: ListTileTitleAlignment.titleHeight` (centres on short tiles and pins 16dp from the top on tiles >72dp), or pad the leading by `(firstLineHeight - iconHeight) / 2` computed from the resolved text style, or keep `top` only when the title actually wraps and use `center` for single-line titles. Widget-level change in `LessonListItem`; do not return to plain centre alignment for multi-line titles.

## Acceptance
- [ ] Phone 375px at 1.0x/1.5x/2.0x: leading icon ink centre is within 2dp of the first title line's ink centre, trailing chevron matches the leading
- [ ] Desktop 1200px+ at 1.0x/2.0x: same
- [ ] Single-line titles keep the current compact card height (no regression of the closed line-2-centring fix)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
