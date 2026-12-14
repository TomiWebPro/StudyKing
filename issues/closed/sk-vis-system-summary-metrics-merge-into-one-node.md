# All five summary KPI tiles merge into one screen-reader node

Status: claimed by sk-fixer-5h at 2026-12-13T21:55:59Z
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261213-055603-44e9abd6/summary_row_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375_dark.png (375px phone, dark)
Source:
- lib/core/widgets/metric_card.dart (MetricCard.build, Semantics ~lines 26-44)
- lib/features/dashboard/presentation/widgets/summary_row.dart (five MetricCard call sites ~lines 69-128; SectionHeader ~line 30)
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (Semantics with `button: true` ~lines 32-36 - the boundary-creating pattern used elsewhere)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (grid `Semantics(container: true, ...)` ~line 333)
- test/features/dashboard/presentation/widgets/summary_row_test.dart (no semantics coverage, ~lines 19-216)

## Current
Every `MetricCard` wraps its content in `Semantics(label: '$label $value', excludeSemantics: true)`
without `container: true` and without any action. With no container and no action there is
no semantics boundary, so all five configurations are absorbed by the nearest ancestor
node - the `SectionHeader` heading node. Dumping the semantics tree of
`DashboardCard(body: SummaryRow(overallStats: OverallStats(accuracy: 85, totalStudyTimeHours: 12.5, dailyActivity: 1234, topicsStudied: 1234, totalAttempts: 1500)))`
at 375px yields exactly one route-level node with

```
label:
  "Summary
  Accuracy 85%
  Study Time 12.5h
  Today 1.23K
  Topics 1.23K
  Total Questions 1.5K"
headingLevel: 3
```

and no per-tile children. A TalkBack/VoiceOver user gets one focus stop for the whole
summary card - it is announced as a level-3 heading followed by five metrics in one long
utterance - and cannot swipe through the tiles individually or re-read a single value.
This holds for en and es and for both the two-column phone layout and the five-across
1200px layout, so the PNGs (which show five clearly separate cards) and the semantics
tree disagree. `DashboardNavCard` (`button: true`) and the heatmap grid
(`container: true`) already create their own nodes; `MetricCard` is the outlier.

## Proposed
Widget-level change in `lib/core/widgets/metric_card.dart`:

```dart
return Semantics(
  container: true,
  label: '$label $value',
  excludeSemantics: true,
  child: GradientContainer(...),
);
```

- Keep the existing label format (it already avoids the duplicated child text that
  `sk-vis-system-duplicate-semantics-labels` fixed).
- Do not add `button: true` - the tiles are not tappable.
- Add a widget test in `summary_row_test.dart` with `SemanticsTester` that asserts the
  "Summary" heading node and five sibling metric nodes are exposed in reading order
  (Accuracy, Study Time, Today, Topics, Total Questions) at 375 and 1200.
- No visual change: the golden PNGs should stay byte-identical.

## Acceptance
- [ ] Phone 375px: the semantics tree exposes the "Summary" heading plus five separate metric nodes in reading order, en and es, at 1.0x and 2.0x; none merged into the heading node
- [ ] Desktop 1200px+: the five-across row exposes the same five nodes in the same order
- [ ] A widget test asserts the node labels/count via SemanticsTester; golden PNGs are unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
