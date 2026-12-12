# Practice mode card icons misalign across a row when titles wrap

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_dark.png (375px phone, dark)
Source:
- lib/features/practice/presentation/widgets/practice_mode_card.dart (PracticeModeCard Column, ~lines 50-85)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (GridView.count, ~lines 94-100)

## Current
`GridView.count` gives every mode tile the same fixed height, but `PracticeModeCard`'s content `Column` uses `MainAxisAlignment.center`. In `es` at 375px, "Repetición Espaciada" wraps to two lines while "Práctica Rápida" stays on one, so the wrapped card's icon + title block is pushed ~10 logical px upward relative to its row neighbours (icon top measured ~437.5dp vs ~447.5dp). Row-mates no longer share an icon baseline, and the shift grows at 1.5x/2.0x where every card wraps differently.

## Proposed
Anchor the card content instead of centering it:
- change the `Column` to `mainAxisAlignment: MainAxisAlignment.start` (keep the existing 8/4 gaps), or
- reserve a fixed line box for title/subtitle (e.g. `SizedBox` sized to two lines) so every card has the same content height.

Widget-level change in `PracticeModeCard`; no grid change required. Make sure the content still fits at 2.0x (see the related text-scale issue `sk-vis-flows-practice-mode-grid-text-scale`).

## Acceptance
- [ ] Phone 375px (es): all icons in one grid row share the same y position at 1.0x
- [ ] Desktop 1200px+ (en/es): no visual regression; at 1.5x/2.0x icons align across each row (or the card uses a documented fixed line box)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
