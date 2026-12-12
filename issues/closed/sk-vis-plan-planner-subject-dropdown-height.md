# Planner subject dropdown renders ~4.5 dp taller than the text fields in the same form

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_dark.png (375px phone, es, dark)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_768_dark.png (768px tablet, es, dark)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (DropdownButtonFormField ~line 414 with InputDecoration ~lines 416-419; sibling TextFields ~lines 439, 450, 491)
- lib/features/planner/presentation/planner_screen.dart (roadmap dialog dropdown already uses `isDense: true`, ~lines 132-140)

## Current
In the Study tab form the Course/Subject `DropdownButtonFormField` (`study_plan_tab.dart:414-431`) renders a ~60.0 dp outlined box while the Days, Hours/Day and Plan-name `TextField`s stacked directly below it are each ~55.5 dp - measured identically on all 8 planner PNGs at 375 and 768, light and dark. Its `InputDecoration` only sets `labelText` and `OutlineInputBorder`, with no `isDense`/`contentPadding`, so the dropdown's intrinsic item height inflates the decorator; its label/value baseline also sits ~2 dp lower than the neighbouring fields'. The result is an uneven vertical rhythm at the top of the form. The same screen already sets `isDense: true` on the roadmap-dialog dropdown (`planner_screen.dart:139`), so this is an inconsistency inside the planner feature itself.

## Proposed
Match the dropdown's field metrics to the text fields: set `isDense: true` (and, if needed, an explicit `contentPadding` equal to the TextField default) on the `InputDecoration` at `study_plan_tab.dart:416-419`. Widget-level change - keep the border style and label text. Optionally extract a shared `InputDecoration` helper for the four controls so they cannot drift again.

## Acceptance
- [ ] Phone 375px: the dropdown outline height equals the neighbouring TextField heights (within 1 dp) in `en` and `es`, light and dark
- [ ] Desktop 1200px+: same equal heights and shared label baseline across the dropdown and the text fields
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md
