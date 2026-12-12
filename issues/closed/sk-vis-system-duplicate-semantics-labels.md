# Dashboard controls repeat their labels in screen-reader output

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_375_dark.png (375px phone, es, dark)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375px phone)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (Semantics ~line 24, MergeSemantics ~line 32, Text(title) ~line 41, Text(subtitle) ~line 43)
- lib/core/widgets/metric_card.dart (Semantics ~line 24, StatTile ~line 29)
- lib/core/widgets/stat_tile.dart (Text(value) ~line 33, Text(label) ~line 34)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (Semantics wrappers ~lines 34, 43, 52 around IconButton tooltips)

## Current
Three dashboard surfaces add a `Semantics(label: ...)` on top of children that already
expose the same text, and Flutter concatenates merged labels with a newline
(`SemanticsConfiguration.absorb` / `_concatAttributedString`), so assistive tech hears
each label twice:
- `DashboardNavCard` announces `Semantics(button: true, label: title)` around a
  `MergeSemantics` Row that already contains `Text(title)` and `Text(subtitle)`:
  "Study, Study, Track your progress, button" (es: "Estudiar, Estudiar, Sigue tu
  progreso, botón").
- `MetricCard` (all five Summary KPI tiles) announces
  `Semantics(label: '$label $value')` around a `StatTile` that paints `Text(value)` and
  `Text(label)`: "Accuracy 85%, 85%, Accuracy".
- `DashboardHeader` wraps each `IconButton` in `Semantics(button: true, label: ...)`
  although the button's own tooltip already contributes the identical label:
  "Export Reports, Export Reports, button" (same for backup and quick guide).
This is a semantics-only defect (pixels are unchanged), so the goldens look correct
while VoiceOver/TalkBack output is noisy and confusing.

## Proposed
Widget-level change: remove the redundant wrappers where the child already provides the
label - drop the outer `Semantics` in `DashboardNavCard` (keep `MergeSemantics`), drop the
outer `Semantics` in `MetricCard`, and drop the three `Semantics` wrappers in
`DashboardHeader` (the `IconButton` tooltip is the label). Where a custom combined label
is genuinely wanted, use `Semantics(container: true, excludeSemantics: true, label: ...)`
so the child text is replaced rather than concatenated. No visible text or layout change.

## Acceptance
- [ ] Phone 375px: a nav card exposes one node reading title then subtitle exactly once, en and es; each header action exposes a single label
- [ ] Desktop 1200px+: each Summary KPI exposes its label and value exactly once (SemanticsTester expectations added to the widget tests)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
