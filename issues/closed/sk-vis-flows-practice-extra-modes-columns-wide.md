# Extra-mode cards stay 2-up and ~506dp wide on tablet/desktop

Status: claimed by codex at 2026-12-12T19:20:18Z
Shard: flows
Screenshots:
- build/screenshots/20261212-152230-40c12c96/practice_screen_en_375_light.png (375px phone, reference: 1 column)
- build/screenshots/20261212-152230-40c12c96/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261212-152230-40c12c96/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-152230-40c12c96/practice_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261212-152230-40c12c96/practice_screen_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildExtraModes, ~line 1415; `columns: isXs ? 1 : 2` at ~line 1459)
- lib/core/utils/responsive.dart (ResponsiveUtils.cardRows, ~line 62)

## Current
`_buildExtraModes` uses `ResponsiveUtils.cardRows(modeCards, columns: isXs ? 1 : 2)`, so every width above 600dp keeps the five extra-mode cards in 2 columns. Measured in `practice_screen_en_1920_light.png` (2x DPR): each card is 1012 device px = 506dp wide inside the 1024dp content column, while the centred icon + title + one-line description ink is only 143dp wide (28% of the card). At 1200 the cards are also 506dp wide. The practice-mode grid directly above uses 5 columns at the same widths (195dp cards at 1920), so the section drops from 5-up density to 2-up with mostly empty cards.

## Proposed
Scale the column count with the breakpoint instead of 1-or-2, e.g. `columns: isXs ? 1 : (isSm ? 2 : (isMd ? 3 : 5))` (768 = 2, 1200/1920 = 5). `cardRows` already stretches each row and shares the final row's columns, so no other layout change is needed. Widget-level change in `_buildExtraModes` only; keep the centred icon/title/description as is.

## Acceptance
- [ ] Phone 375px: single full-width column unchanged
- [ ] Tablet 768px: two columns; desktop 1200/1920px: five columns (each extra-mode card ~195dp at 1200+, matching the mode grid above)
- [ ] en and es, light and dark, 1.0x and 2.0x text scale: no overflow or clipped description
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
