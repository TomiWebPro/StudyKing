# Nav card 2.0x golden uses short fixture strings - the real es dashboard strings would overflow the 120dp cell

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-125555-c2408d63/dashboard_nav_card_es_375_light.png (375px phone, es, 1.0x)
- build/screenshots/20261213-125555-c2408d63/dashboard_nav_card_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261213-125555-c2408d63/dashboard_nav_card_en_375x2.0_light.png (375px phone, en, 2.0x text)
Source:
- test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart (buildCard fixture strings, ~lines 31-40; fixed 375x120 cell, ~line 48)
- lib/features/dashboard/presentation/dashboard_screen.dart (_buildSessionHistoryCard passes l10n strings, ~lines 656-662)
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (title/subtitle Text in a Column inside the Row, no maxLines/ellipsis, ~lines 43-72)
- lib/l10n/app_es.arb (sessionHistory "Historial de sesiones", ~line 2035; sessionHistoryDescription "Revisar sesiones de estudio anteriores", ~line 7209)

## Current
The nav-card golden injects short fixture strings ("Estudiar" / "Siga su progreso", 8 + 16 chars) instead of the strings the dashboard actually passes ("Historial de sesiones" / "Revisar sesiones de estudio anteriores", 22 + 37 chars - 2.75x / 2.3x longer). The text-scale sweep therefore validates a much smaller text block than production: in `dashboard_nav_card_es_375x2.0_light.png` the text ink already spans y=44..192 device px inside the 240px (120dp @2x) cell, i.e. 148 of the 192 device px between the 12dp card paddings (77%), with only 24 device px (12dp) left before the bottom padding edge. The widget has no maxLines/ellipsis, so with the real strings the 2.0x cell cannot fit and the golden would hit a RenderFlex overflow instead of a comparable image - the exact regression the sweep is meant to catch.

## Proposed
Test-level change in `dashboard_nav_card_golden_test.dart` (the harness already wraps the widget in a MaterialApp with AppLocalizations delegates, so the real strings are available through `AppLocalizations.of(context)` in a Builder): build the card with the longest real dashboard entry (Session History) rather than hand-written fixtures, and size the sweep cell to the measured 2.0x content height (e.g. 375x180) so the worst case is actually rendered. If a fixed 120dp card height is the intended product shape, make the text column flexible with explicit maxLines/ellipsis in `dashboard_nav_card.dart` first so the real strings degrade gracefully instead of overflowing.

## Acceptance
- [ ] Phone 375px: the es nav-card golden uses the real dashboard strings ("Historial de sesiones" / "Revisar sesiones de estudio anteriores"), and the 2.0x cell renders without a RenderFlex overflow
- [ ] Desktop 1200px+: the same real strings are used at the wide layout, with the card content fully visible
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (golden matrix via `visualMatrix`, no production edits unless the flex/ellipsis strategy is chosen)
