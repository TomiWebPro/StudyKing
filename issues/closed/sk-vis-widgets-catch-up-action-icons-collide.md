# Redistribute and Regenerate share the refresh icon, and the destructive action is the weakest button

Status: claimed by codex at 2026-12-12T19:15:01Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-133052-c3c16f7e/overlay_catchUp_en_375_light.png (375px phone)
- build/screenshots/20261212-133052-c3c16f7e/overlay_catchUp_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-133052-c3c16f7e/overlay_catchUp_es_375_light.png (375px phone, es)
Source:
- lib/features/planner/presentation/widgets/catch_up_sheet.dart (CatchUpSheet: Redistribute `ElevatedButton.icon` + `Icons.refresh` ~lines 71-79; Extend `Icons.date_range` ~lines 81-91; Regenerate `OutlinedButton.icon` + `Icons.refresh` ~lines 93-103)
- lib/features/planner/presentation/widgets/adherence_banner.dart (`TextButton.icon` + `Icons.refresh` for Redistribute ~lines 56-75 and for Regenerate ~lines 77-88)
- lib/features/planner/presentation/planner_screen.dart (`AppBarAction(Icons.refresh, …)` for Redistribute ~line 303 and for Regenerate ~line 310)

## Current
In the catch-up sheet the action that reschedules ("Redistribute missed lessons") and the action that discards and rebuilds the plan ("Regenerate the plan") are drawn with the same `Icons.refresh` glyph, while "Extend the plan" gets its own `Icons.date_range`. Measured on the 375 golden, the two solid `ElevatedButton`s are 343×44dp (y≈602–646 and 662–706) while Regenerate is a 343×44dp `OutlinedButton` with only a 1dp `outline` border (y≈722–765.5): the irreversible action has the lowest emphasis and no visual distinction from the reschedule action. The same icon collision repeats in the adherence banner and in the planner app-bar menu (two `refresh` commands).

## Proposed
Widget-level: give the three strategies distinct icons (keep `Icons.refresh` for Redistribute, use e.g. `Icons.autorenew`/`Icons.restart_alt` for Regenerate, keep `Icons.date_range` for Extend) and give Regenerate the app's destructive treatment (`colorScheme.error` foreground/outline, or a confirmation step before discarding the plan) in the sheet, the adherence banner and the app-bar menu. Copy, order and the three-strategy flow stay unchanged.

## Acceptance
- [ ] Phone 375px: the catch-up sheet shows three distinct icons; Regenerate is visually distinguishable as destructive from Redistribute and Extend, and the same mapping is used in the adherence banner and app-bar menu
- [ ] Desktop 1200px+: same icons and emphasis, no layout change to the 640dp sheet
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
