# Overlay surfaces (dialogs, bottom sheets, snackbars) never appear in the golden matrix

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone; "Weak Areas" card is the trigger for WeakAreasSheet)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone; roadmap create/delete dialogs and the catch-up sheet are opened from this screen)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone; error card with Retry, settings dialogs, snackbars)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop; image-source and canvas dialogs)
Source:
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (WeakAreasSheet.show / showModalBottomSheet, ~line 115)
- lib/features/practice/presentation/screens/practice_screen.dart (WeakAreasSheet.show call, ~line 1011)
- lib/features/planner/presentation/planner_screen.dart (roadmap create dialog ~line 101; delete confirm ~line 228; catch-up sheet ~line 416; snackbars ~lines 259, 274)
- lib/features/mentor/presentation/mentor_screen.dart (showDialog ~lines 225, 518, 630, 964, 1439; showSnackBar ~lines 504, 1257, 1738)
- lib/features/teaching/presentation/tutor_screen.dart (showDialog ~lines 406, 488)

## Current
All 165 PNGs in this run are base pages: not a single dialog, modal bottom sheet or snackbar is rendered anywhere in the matrix, even though every goldened screen opens overlays - `grep -rl "showModalBottomSheet|showDialog" lib/features` finds 39 files, and the screens captured in this run call them directly (practice WeakAreasSheet, planner roadmap dialogs + catch-up sheet, mentor settings/confirm dialogs, tutor image-source/canvas dialogs). The PNGs therefore show the triggers but never the surfaces they open. Those surfaces carry the densest controls in the app (list tiles, chips, sliders, destructive confirm buttons) and the tightest vertical budget (a sheet is capped at ~half the 375x800 phone), so they are exactly where `es` overflow, 48dp tap-target and contrast regressions will surface first - and they are invisible to the loop. This is distinct from the already-filed empty/loading/error gap: those are states of a page, these are separate overlay widgets with their own layout.

## Proposed
Test-level (harness) fix, no production UI change: add widget goldens for the highest-traffic overlays, following the existing `renderWidgetToPng`/`expectVisualGolden` helpers:
- `WeakAreasSheet` in empty and populated states (practice),
- the planner catch-up sheet (`_showCatchUpForMenu`),
- one destructive confirmation dialog (e.g. planner roadmap delete `showDialog<bool>`),
- one snackbar variant (error tone) rendered via `ScaffoldMessenger`.
Scope each to `en` + `es` at 375px and 1200px, light theme first. If an overlay overflows in `es` at 375 once rendered, file that as its own defect instead of masking the exception.

## Acceptance
- [ ] Phone 375px: WeakAreasSheet (empty + populated), the planner catch-up sheet, one confirm dialog and one error snackbar each exist as `en` and `es` goldens
- [ ] Desktop 1200px+: the same four overlays are goldened at 1200
- [ ] No overlay golden throws a RenderFlex overflow that is silently discarded
- [ ] No `flutter analyze` warnings; affected golden tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
