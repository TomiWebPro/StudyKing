# Extra-mode cards in a two-column run have unequal heights and double the row gap

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_768_light.png (768px tablet)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200x2.0_light.png (1200px desktop, text scale 2.0)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildExtraModes, ~line 1388; Wrap ~line 1431; _ExtraModeCard, ~line 1489)

## Current
The extra modes (Exam Mode, Source Practice, At-Risk Questions, Question Bank, Exam History) are laid out as a `Wrap(spacing: 8, runSpacing: 8)` of fixed-width cards, and each `_ExtraModeCard` adds its own `Padding(bottom: 8)` (line 1490). Two consequences:
1. `Wrap` lays each child out at its intrinsic height and top-aligns them (`WrapCrossAlignment.start`), so a card whose description wraps to two lines is taller than its neighbour and the pair has mismatched bottoms with a visible hole under the shorter card. In `practice_screen_es_768_light.png` the "Preguntas en Riesgo" pair sits next to a one-line "Banco de Preguntas" card; the es description is 57 characters and wraps at tablet width. At textScale 2.0 the mismatch appears in `en` too.
2. Vertical gutter between runs = `runSpacing 8 + card bottom padding 8 + Card margins` (~24px) while the horizontal gutter is only `spacing 8 + Card margins` (~16px), so rows are spaced differently than columns.

## Proposed
Widget-level fix in `_buildExtraModes`/`_ExtraModeCard`: lay the cards out as stretched rows instead of a free `Wrap` (e.g. one `Row(crossAxisAlignment: CrossAxisAlignment.stretch)` per pair, or a `GridView`/`Table` with a fixed `mainAxisExtent`), and remove the per-card `Padding(bottom: 8)` so `spacing`/`runSpacing` are the single source of gutters. Use 12 for both to match the mode grid.

## Acceptance
- [ ] Desktop 768/1200 at 1.0x: both cards in every extra-mode row share the same height and bottom edge; no vertical hole under the shorter card.
- [ ] Row gap equals column gap (12) at 375/768/1200, in `en` and `es`, light and dark.
- [ ] Phone 375px: single full-width column unchanged; no overflow at textScale 2.0.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
