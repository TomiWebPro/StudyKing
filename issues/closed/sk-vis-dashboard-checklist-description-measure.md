# First checklist item's description is squeezed into a ~110px column by the Next Step badge

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (subtitle Row: `Next Step` chip ~lines 255-275, description `Expanded` ~lines 276-287)

## Current
On the 375px golden the first incomplete checklist item renders its `Next Step` pill in the same Row as the description, so the description `Expanded` only gets what the chip leaves over. Measured on `dashboard_screen_en_375_light.png` (2x DPR): the highlighted item's description starts at x=180 logical and wraps into 3 lines ("Create your first" / "subject to organize" / "your study material"), while the next, non-highlighted item's description starts at x=109 and wraps into 2 lines - a ~108px column versus ~189px for the same text role in the same list. In `es` the wider "Próximo paso" pill pushes the description to x≈206 and it wraps into 5 lines ("Cree su primera" / "materia para" / "organizar su" / "material de" / "estudio"). The item that is supposed to stand out is the tallest and narrowest row in the checklist.

## Proposed
Take the badge out of the description row. Cheapest option: move it into the title Row (the title "Add Subject" ends at x≈190 on the 375 golden, well before the chevron at x≈315, so there is room), or render it as its own line above the title / below the description. Keep the existing border highlight, the chip styling and the item order unchanged. Widget-level change in `empty_dashboard_checklist.dart` only.

## Acceptance
- [ ] Phone 375px: the first item's description shares the sibling items' left edge (~109 logical px) and wraps at full width (2 lines in `en`, ≤3 in `es`), while the Next Step badge stays visible
- [ ] Desktop 1200px+: title, badge and description still read on one row with no regression in the checklist card
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
