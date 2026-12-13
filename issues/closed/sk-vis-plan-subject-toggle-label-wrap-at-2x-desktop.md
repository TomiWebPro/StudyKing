# Subject-mode SegmentedButton wraps only the longer label at 2.0x text on desktop

Status: claimed by codex at 2026-12-12T19:16:19Z
Shard: plan
Screenshots:
- build/screenshots/20261212-123533-ec089636/planner_screen_en_1200x2.0_light.png (1200px desktop, en, 2.0x text)
- build/screenshots/20261212-123533-ec089636/planner_screen_es_1200x2.0_light.png (1200px desktop, es, 2.0x text)
- build/screenshots/20261212-123533-ec089636/planner_screen_en_1200x1.5_light.png (1200px desktop, en, 1.5x reference)
- build/screenshots/20261212-123533-ec089636/planner_screen_en_1200_light.png (1200px desktop, 1.0x reference)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (SegmentedButton<bool> "one/several subjects" inside `SizedBox(width: 420)`, direction heuristic, ~lines 339-379)

## Current

At 1200px width with 2.0x text scale the "One subject / Several subjects" toggle stays horizontal: the `direction` check compares the scaled label estimate (`MediaQuery.textScalerOf(context).scale(14) * 28` = 392) against `MediaQuery.sizeOf(context).width` (1200) instead of the 420dp box the control is actually placed in. Inside that box "Several subjects" wraps onto two lines ("Several" / "subjects"; es "Varias" / "materias") while "One subject" ("Una materia") stays on one line, so the two segments end up with different heights and their labels are no longer vertically aligned with each other. At 1.5x both labels still fit on one line, and at 375px the control already switches to `Axis.vertical` (that case is covered by the closed `sk-vis-plan-subject-toggle-vertical-labels-large-text`).

## Proposed

Widget-level change in `study_plan_tab.dart`: make the direction decision account for the control's own width instead of the screen width, so the large-text case falls back to the vertical layout that already exists for xs. Concretely, extend the condition to flip to `Axis.vertical` at 2.0x regardless of screen width, e.g. `MediaQuery.textScalerOf(context).scale(14) >= 28 || scale(14) * 28 > min(420, availableWidth)`, keeping horizontal at 1.0x/1.5x. Alternative if vertical on desktop is not wanted: let the `SizedBox` width grow with the text scale (`420 * scale.clamp(1, 2)`, capped to the form width) so both labels fit on one line, or wrap each segment label in a `Text` with `softWrap: false` + `TextOverflow.ellipsis` and give the segments an equal fixed height. Keep the 1.0x render and the 375px behaviour unchanged.

## Acceptance

- [ ] Phone 375px: unchanged - vertical toggle, both labels fully readable at 1.0x-2.0x in en and es
- [ ] Desktop 1200px+ at 2.0x: both segments have the same height and each label renders on a single line (no mid-label wrap), en and es, light and dark
- [ ] Desktop 1200px+ at 1.0x and 1.5x: pixel-identical to today
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
