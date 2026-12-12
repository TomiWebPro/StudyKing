# Practice mode cards' tinted background only covers the content width

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z (took over from codex-vis-fixes, stale)
Shard: flows
Screenshots:
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_1200_dark.png (1200px desktop, dark)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_375_light.png (375px phone)
Source:
- lib/features/practice/presentation/widgets/practice_mode_card.dart (Stack, ~line 38; Container with the tinted decoration, ~lines 40-77)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (GridView.count using PracticeModeCard, ~lines 94-177)

## Current
In the "Practice Modes" grid every card shows its rounded tinted panel
(`color.withValues(alpha: 0.1)`) only behind the intrinsic width of the
icon/title/subtitle column: at 1200px the card is ~533 logical px wide but the
tint is only ~285 px (about 53%), and at 1920 it is ~286 px of a ~910 px card.
The Column is centred inside that narrow strip, so the icon/title/subtitle sit
visually left-of-centre inside the card, and the right part of the card is plain
surface with no tint. Same geometry in dark mode (`practice_screen_en_1200_dark.png`).

Root cause: the `Stack` has the default `StackFit.loose`, so its non-positioned
`Container` child is laid out with loose constraints and shrink-wraps to the
Column instead of filling the card.

## Proposed
Widget-level fix in `practice_mode_card.dart`: make the tinted panel fill the
card, e.g. `Stack(fit: StackFit.expand, ...)`, or drop the Stack and wrap the
Column in a `DecoratedBox`/`Container(width: double.infinity, decoration: ...)`.
No changes to the grid, colours, spacing or text styles.

## Acceptance
- [ ] Phone 375px: each mode card's tint spans the full card width and the icon/title/subtitle are centred within the card
- [ ] Desktop 1200px+: tint spans 100% of the card width (not ~53%), in light and dark themes
- [ ] `es` locale: no change in behaviour other than the tint width
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
