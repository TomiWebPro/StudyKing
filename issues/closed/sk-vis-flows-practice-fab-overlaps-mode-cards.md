# Practice FAB floats on top of the mode cards instead of clearing them

Status: claimed by codex at 2026-12-12T19:20:12Z
Shard: flows
Screenshots:
- build/screenshots/20261212-111035-b3466b63/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-111035-b3466b63/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261212-111035-b3466b63/practice_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text scale)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (Scaffold.floatingActionButton, ~lines 1051-1059)
- lib/features/practice/presentation/screens/practice_screen.dart (_buildFloatingActionButton, ~lines 1069-1112)
- lib/features/practice/presentation/screens/practice_screen.dart (bottom padding only for large-phone layout, ~lines 1045-1050)

## Current

The extended "Practice" FAB is anchored bottom-right over the scrollable body. At 375 it covers the bottom-right corner of the weekly-activity card; at 768 it sits on the last extra-mode card ("Source Practice", measured FAB box x 632-752, y 952-1008 over card bounds x ~390-752, y ~900-1012); at 1200 with 2.0x text it covers the top-right of a mode card right where the title/subtitle start. Taps in that corner hit the FAB, not the card. Only the large-phone layout gets an 80 px bottom reserve (`Padding(bottom: 80)`); every other width has no reserve, so the last row can never scroll clear of the FAB.

## Proposed

Reserve space for the FAB at every breakpoint instead of only the large-phone layout: add a bottom content inset equal to the FAB height plus its margin (or use `Scaffold` bottom padding / a bottom bar) so the scrollable can always bring the last card fully above the FAB. Keep the FAB itself where it is; this is a widget-level layout fix in `practice_screen.dart`, no visual redesign.

## Acceptance

- [ ] Phone 375px: at max scroll no card text or tap target sits under the FAB; the weekly-activity card is fully readable
- [ ] Tablet 768px: the last mode card clears the FAB at max scroll
- [ ] Desktop 1200px+ at 1.0x and 2.0x text scale: same, FAB never covers an interactive card
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (add a widget assertion for the bottom inset)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
