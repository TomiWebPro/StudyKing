# Practice mode grid stops growing at 1.5x while text keeps scaling

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/flows-audit/practice_screen_en_1200x1.0_light.png (1200px desktop, 1.0x)
- build/screenshots/flows-audit/practice_screen_en_1200x1.5_light.png (1200px desktop, 1.5x)
- build/screenshots/flows-audit/practice_screen_en_1200x2.0_light.png (1200px desktop, 2.0x)
Source:
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (GridView.count `childAspectRatio`, ~line 100)
- lib/features/practice/presentation/widgets/practice_mode_card.dart (Column content, ~lines 50-85)

## Current
`childAspectRatio: (1.2 / MediaQuery.textScalerOf(context).scale(1.0)).clamp(0.8, 1.5)`
means that from 1.5x upward the aspect ratio is pinned at 0.8: the tile height no
longer follows the text. At 2.0x the text is twice as tall but the cell only
1.5x taller than at 1.0x, so:
- 1200px, 2.0x (`practice_screen_en_1200x2.0_light.png`): cells are ~455x569 with
  the icon/title/subtitle floating in a large empty band - wasted space instead
  of a content-sized tile.
- 375px, 2.0x (same code path, no phone text-scale golden exists): 2-column grid
  gives a ~169x212 cell, while icon (32) + 3 title lines + 3 subtitle lines +
  padding need ~260px. `PracticeModeCard`'s Column has no `Flexible`/scroll, so
  it overflows at phone width.

## Proposed
Make tile height follow the scaled text instead of clamping it:
- lower the clamp floor (e.g. ~0.55-0.6), or
- at textScale >= 1.5 replace `GridView.count` with a content-sized layout
  (Wrap / `mainAxisExtent` computed from the scaled text metrics),
and make the card Column `mainAxisSize: MainAxisSize.min` with `Flexible`
around title/subtitle so extra height is absorbed instead of overflowing.
Widget-level change (`PracticeModeGrid` / `PracticeModeCard`); add a 375px
text-scale golden so the phone case is covered.

## Acceptance
- [ ] Phone 375px at 2.0x: no RenderFlex overflow stripes in any mode card; title/subtitle fully readable
- [ ] Desktop 1200px+ at 2.0x: card height hugs content (no half-empty card band); 1.0x layout unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
