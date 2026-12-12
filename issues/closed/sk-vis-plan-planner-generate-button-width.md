# Planner: "Generate Plan" CTA hugs its label instead of matching the form width

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_light.png (375px phone, es)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (Semantics + FilledButton.icon, ~line 500-512)

## Current
At 375px the primary "Generate Plan" `FilledButton.icon` measures ~157x42 logical px (x 11..168, y 431..472), while every control above it — Course/Subject dropdown, Days, Hours per Day, Plan name — is full form width (~350px, x 12..362). The main action therefore reads like a secondary chip, anchored to the left with ~190px of dead space to its right, and it is visually weaker than the text fields it submits. The same intrinsic 157px width is kept at 1200px (x 31..188) inside an ~1136px-wide form. (`planner_screen_es_375_light.png` shows the same geometry with the Spanish label.)

## Proposed
Make the primary action scale with the form on phone, and stay intrinsic on larger widths:
- `< 600px` (xs): wrap the button in `SizedBox(width: double.infinity, child: FilledButton.icon(...))` so it spans the same left/right edges as the outlined fields, icon and label centered.
- `>= 600px`: keep the current intrinsic width, left-aligned with the field column (no change).
This is a widget-level change confined to `StudyPlanTab` (the button is already inside a `Semantics` wrapper; keep the wrapper outside the `SizedBox` so the semantics label/tap target is unaffected). Do not change the button's height or color role.

## Acceptance
- [ ] Phone 375px (`en` and `es`): the Generate Plan button's left/right edges match the Plan name field's edges; no clipped or wrapped label.
- [ ] Desktop 1200px+: button remains intrinsic-width and left-aligned with the field column; no other element moves.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the planner goldens).
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
