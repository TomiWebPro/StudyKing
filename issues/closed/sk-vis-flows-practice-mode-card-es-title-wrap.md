# Practice mode cards: Spanish title wrap misaligns subtitles within a row

Status: claimed by codex at 2026-12-12T19:20:55Z
Shard: flows
Screenshots:
- build/screenshots/20261212-122856-3fadfd55/practice_modes_es_375_light.png (375px phone, es)
- build/screenshots/20261212-122856-3fadfd55/practice_modes_en_375_light.png (375px phone, en)
- build/screenshots/20261212-122856-3fadfd55/practice_modes_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/practice/presentation/widgets/practice_mode_card.dart (title Text ~lines 65–72, subtitle ~lines 74–80)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (ResponsiveUtils.cardRows, ~lines 103–112 and 196)

## Current
At 375px in `es`, "Repetición espaciada" wraps to two lines (OCR baselines: "Repeticion" y=234, "espaciada" y=276) while "Spaced Repetition" fits on one line in `en` (y=234). The card subtitle consequently sits at y=323 in the Spanish right-hand card versus y=283 in its Spanish left-hand neighbour (20dp lower), and the row grows ~21dp taller only because of the longer ES copy. The two cards in the same row no longer share an internal baseline.

## Proposed
Reserve a fixed two-line title slot in `PracticeModeCard` (e.g. `SizedBox(height: 2 * titleLineHeight)` or `Text(maxLines: 2, overflow: TextOverflow.ellipsis)` inside a fixed-height box) so the subtitle starts at the same y for one-line and two-line titles in every locale; alternatively shorten the ES copy. Widget-level change in practice_mode_card.dart.

## Acceptance
- [ ] Phone 375px: in `es` and `en`, every subtitle in a grid row starts within 1dp of its neighbour
- [ ] Desktop 1200px+: long titles are not clipped and the reserved slot adds no visible dead space for one-line titles
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
