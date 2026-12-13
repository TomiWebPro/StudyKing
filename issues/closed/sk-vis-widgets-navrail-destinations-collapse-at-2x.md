# Navigation rail drops every unselected label at 2x and collapses destinations below the 48dp target

Status: claimed by codex at 2026-12-12T19:10:47Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-174926-d35d279e/app_shell_en_1200_light.png (1200px desktop, 1x baseline)
- build/screenshots/20261212-174926-d35d279e/app_shell_en_1200x2.0_light.png (1200px desktop, 2x text)
- build/screenshots/20261212-174926-d35d279e/app_shell_es_1200x2.0_dark.png (1200px desktop, 2x text, dark, es)
Source:
- lib/main.dart (StudyKingShell, NavigationRail `labelType` ternary ~lines 892-899)

## Current
At 1x the desktop rail shows icon + label for every destination (icon-centre pitch ~64dp). At 2x the ternary `MediaQuery.textScalerOf(context).scale(14) > 21 ? NavigationRailLabelType.selected : all` hides all unselected labels, so each unselected destination collapses to a 44dp-tall ink target (32dp indicator + 12dp M3 bottom spacing), while the selected destination stays ~80dp tall with its label and the phone `NavigationBar` stays 80dp. Measured icon pitch at 2x is 44/44/45dp for the four unselected destinations, identical in en/es and light/dark. The rail stays 112dp wide, so the hidden labels leave no alternate affordance beyond the Tooltip. The 2x rail and the 375px bottom bar therefore disagree about how navigation adapts to text scale.

## Proposed
Shell-level fix in `main.dart` (one widget):
- Prefer keeping labels at 2x: `labelType: NavigationRailLabelType.all` and let the rail take the space (raise `minWidth` to ~96-120dp, wrap the existing 96dp label to 2 lines, `scrollable: true` is already set).
- If hiding labels is preferred, enforce a minimum 48dp destination height (e.g. wrap the destination icon in `SizedBox(height: 48)`) and keep a visible label for the selected item plus the existing Tooltip for the rest.
- Do not change the phone `NavigationBar`.

## Acceptance
- [ ] Desktop 1200px+ at 2x: every rail destination has a tap target >= 48dp and either keeps its label or has an equivalent visible affordance
- [ ] Desktop 1200px+ at 1.5x/2x in en/es and light/dark: no label overflows the rail (the regression sk-vis-system-navrail-label-overflow must not return)
- [ ] Phone 375px: bottom navigation unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
