# Vertical subject-mode SegmentedButton does not grow with text scale and centres its two labels differently

Status: claimed by codex-study at 2026-12-12T10:38:59Z
Shard: plan
Screenshots:
- build/screenshots/20261212-061623-4fbea8b7/planner_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261212-061623-4fbea8b7/planner_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-061623-4fbea8b7/planner_screen_en_375x1.5_light.png (375px phone, 1.5x text)
- build/screenshots/20261212-061623-4fbea8b7/planner_screen_es_375x1.5_light.png (375px phone, es, 1.5x text)
- build/screenshots/20261212-061623-4fbea8b7/planner_screen_en_375_light.png (375px phone, 1.0x reference - horizontal direction)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (SegmentedButton<bool> "one/several subjects", direction switches to Axis.vertical on xs when text scale > 20, ~lines 343-368)

## Current
At 375px the subject-mode toggle flips to `Axis.vertical` from 1.5x text scale. Measured from the PNG border rows and glyph ink (dp):

- 1.0x (horizontal): control is 39dp tall (y 157-196), labels fit comfortably.
- 1.5x (vertical): the two segments are y 171-214.5 and 215-258 - about 43dp each.
- 2.0x (vertical): the segments are y 242-285.5 and 286-328.5 - still about 43dp each, i.e. identical to 1.5x even though the text line nearly doubles.

Inside those fixed 43dp rows the labels are not centred the same way:
- 2.0x: "One subject" ink y 251-276.5 (8.5dp above / 9dp below), "Several subjects" ink y 299-324.5 (13dp above / 4dp below). The second label sits ~4.5dp lower than the first relative to its row, and its descender is only 4dp from the bottom border.
- 1.5x: the same offset ("One subject" 182.5-202.5 in 171-214.5 vs "Several subjects" 230.5-250.5 in 215-258).
- Same numbers in `es` ("Una materia" / "Varias materias"), so it is not a glyph-specific accident.

The vertical variant therefore stays at the Material minimum row height while the scaled label fills it, and the second row's label is bottom-heavy.

## Proposed
Widget-level change in `study_plan_tab.dart`: stop relying on the stock vertical `SegmentedButton` for the large-text case. Either
1. give it a `style` whose `minimumSize`/`padding` scales with the text scaler (e.g. `minimumSize: Size(64, 48 * scale)` and `padding: EdgeInsets.symmetric(vertical: 8 * scale)`) so both rows grow with the label, or
2. replace it on xs + large text with a Column of two full-width selectable rows (e.g. `RadioListTile`-style or `OutlinedButton` rows) so each row is sized by its label and centring is trivial.

Keep the current SegmentedButton for 1.0x and for non-xs widths (horizontal direction), so the default goldens are unchanged.

## Acceptance
- [ ] Phone 375px at 1.5x/2.0x: each segment is at least as tall as its scaled label plus 8dp top and bottom padding, and both labels are centred within 1dp of each other, in `en` and `es`; no descender closer than 8dp to a border.
- [ ] Desktop 1200px+ and phone 1.0x: the control stays horizontal and pixel-identical to today.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
