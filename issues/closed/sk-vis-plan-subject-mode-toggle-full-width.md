# Subject-mode SegmentedButton stretches across the whole form column at tablet/desktop widths

Status: claimed by codex-study at 2026-12-12T10:38:59Z
Shard: plan
Screenshots:
- build/screenshots/20261212-104231-c844b673/planner_screen_en_768_light.png (768px tablet)
- build/screenshots/20261212-104231-c844b673/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-104231-c844b673/planner_screen_en_1440_light.png (1440px desktop)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (SegmentedButton<bool> "one / several subjects", ~lines 343-372)

## Current
The "One subject / Several subjects" toggle is wrapped in `SizedBox(width: double.infinity)`, so from tablet width up it fills the entire form column (up to the 840dp form cap on desktop): at 768 the selected segment measures ~365dp and at 1200/1440 ~418dp, each holding a two-word label centred in a huge empty pill. The control visually outweighs every field below it, and its width carries no meaning - segment width is unrelated to label length. At 375 it switches to `Axis.vertical` (the `scale(14) * 28 > width` check), so this is specifically the horizontal, >=sm layout.

## Proposed
Widget-level change in `study_plan_tab.dart`: keep the existing `direction` logic (vertical on xs / large text) but stop stretching the horizontal control - wrap the `SegmentedButton` in `Align(alignment: Alignment.centerLeft)` plus a `ConstrainedBox(maxWidth: 360..420)` (or `IntrinsicWidth`) so the two segments are equal-width but sized to their labels. On xs the vertical toggle may keep full width (it reads as a list of two options). Do not touch the toggle's theming or labels (those are tracked separately in `sk-vis-widgets-selection-controls-unthemed` and `sk-vis-plan-subject-toggle-vertical-labels-large-text`).

## Acceptance
- [ ] Phone 375px: unchanged - vertical toggle renders both labels fully at 1.0x-2.0x with no clipping.
- [ ] Desktop 1200px+: the toggle no longer spans the 840dp form column; it is left-aligned, at most ~420dp wide, with the two labels centred in equal segments.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
