# Practice KPI row shrinks one value but not its sibling at 2.0x text scale

Status: open
Shard: flows
Screenshots:
- build/screenshots/20261213-035135-f4211e14/practice_screen_en_375x2.0_light.png (375px phone, 2.0x text scale)
- build/screenshots/20261213-035135-f4211e14/practice_screen_en_375x2.0_dark.png (375px phone, dark, 2.0x text scale)
- build/screenshots/20261213-035135-f4211e14/practice_screen_es_375x2.0_light.png (375px phone, es, 2.0x text scale)
- build/screenshots/20261213-035135-f4211e14/practice_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text scale)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (PracticeScreen._buildActivitySection, ~line 1158; MetricCard usage ~lines 1191-1208; _metrics ~line 1152)
- lib/core/widgets/stat_tile.dart (StatTile.build value FittedBox, ~line 88)
- lib/core/widgets/metric_card.dart (MetricCard, ~line 34)

## Current
At 375px with 2.0x text scale the "This Week" tile value "25 questions" is clamped by the
per-tile `FittedBox(BoxFit.scaleDown)`: measured from the PNG with OCR word boxes it renders
~36-47px tall, while the neighbouring Accuracy value "80%" renders 64px tall - exactly 2x its
32px height at 1.0x. The same mismatch appears in `es` ("25 preguntas" clamped, "80%" not) and
in dark mode. Because the scaled-down value occupies less vertical space, the captions no
longer share a baseline: "This Week" starts at y=1146 while "Accuracy" starts at y=1197
(~25 logical px lower at 2x). At 1200px the three-column row has enough width, the clamp
disappears ("25" is 64px tall) and the captions align, so the defect is phone-only.
The FittedBox itself is intentional overflow protection, but applying it per value means the
longest sibling is the only one that shrinks, producing two KPI sizes in one row and drifting
captions.

## Proposed
Widget-level: keep one visual value size per metric row. Either (a) reserve a fixed value
height in `StatTile` (height = `textScaler.scale(kpi font size) * line height`) so every
caption starts at the same y even when a value is scaled down, and cap the shrink (e.g. a
minimum scale, wrapping to two lines below it), or (b) measure all values in a group and apply
the smallest required scale to every sibling so they stay visually equal. Screen-level:
`_metrics()` could opt into the grouped variant for the activity row. No colour or typography
changes, and the 1200px+ layout stays as-is.

## Acceptance
- [ ] Phone 375px at 2.0x (en + es, light + dark): all activity KPI values in a row render at the same effective size, and the "Accuracy" / "This Week" captions share one baseline.
- [ ] Desktop 1200px+: unchanged (values already render at full 2.0x size there).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
