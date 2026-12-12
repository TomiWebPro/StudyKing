# Lesson tile icons centre on the second title line at 1.5x/2.0x text scale

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/flows-audit/lesson_list_en_375_light.png (375px phone, 1.0x reference)
- build/screenshots/flows-audit/lesson_list_en_375x1.5_light.png (375px phone, 1.5x)
- build/screenshots/flows-audit/lesson_list_en_375x2.0_light.png (375px phone, 2.0x)
Source:
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem, ListTile leading/trailing, ~lines 31-48)

## Current
`ListTile` sets `leading: _statusIcon(...)` and `trailing: Icon(Icons.play_arrow)`
without `titleAlignment`. Material 3's default (`threeLine`, resolving to
centre for non-three-line tiles) centres both on the whole tile. At large text
scales the title wraps to two lines, so the icons land beside the *second*
line instead of the first:
- 1.5x: card 1 spans y128-363 (px), title line 1 y159-214, line 2 starts y226;
  the book icon spans y226-265 - exactly the second line.
- 2.0x: card 2 spans y448-751, "Linear" y487-536, "Equations" starts y580; the
  book icon spans y580-619. The trailing play arrow is likewise tile-centred.

## Proposed
Set `titleAlignment: ListTileTitleAlignment.top` on the `ListTile` so leading
and trailing icons track the first title line at every text scale (or derive
`isThreeLine` from the actual wrap and cap the title at 2 lines with ellipsis).
Widget-level change in `LessonListItem`.

## Acceptance
- [ ] Phone 375px at 1.5x and 2.0x: leading book icon and trailing arrow align with the first title line, not the tile centre
- [ ] Desktop 1200px+ at 1.0x: layout unchanged (icons still look correct on single-line titles)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
