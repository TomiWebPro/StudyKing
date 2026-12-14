# Chart legends draw the same series-swatch role five different ways

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-010351-e5b8815d/tutor_screen_en_375_light.png (375px phone, StudyChart legend)
- build/screenshots/20261213-010351-e5b8815d/daily_activity_heatmap_en_375_light.png (375px phone, heatmap legend)
- build/screenshots/20261213-010351-e5b8815d/dashboard_screen_en_375_light.png (375px phone, weekly-chart and due-reviews legends)
Source:
- lib/core/widgets/study_chart.dart (legend, ~lines 54-79)
- lib/features/dashboard/presentation/widgets/weekly_chart.dart (no-activity legend, ~lines 110-127)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_swatch ~lines 416-448, _buildLegend ~lines 450-475)
- lib/core/widgets/practice_performance_card.dart (topic dot, ~line 62)
- lib/features/dashboard/presentation/widgets/due_reviews_card.dart (subject dot, ~lines 65-70)

## Current

The same "colored marker + label" role is rendered five ways:
- StudyChart: 10dp filled circle, 6dp gap, `labelMedium` in `onSurface`.
- WeeklyChart "No activity": 12x12 outlined rounded square (radius 2), 6dp gap, `bodySmall` in `onSurfaceVariant`.
- Heatmap: cell-sized bordered swatches with an inner mini-bar, 4dp gaps.
- PracticePerformanceCard: 6dp (compact) or 8dp filled circle, 8dp gap.
- DueReviewsCard: 12dp filled circle, 8dp gap.

Marker size spans 6-12dp, the gap 4-8dp, and the label switches between `labelMedium` and `bodySmall`; only some markers have an outline. On the tutor chart the 10dp dots read as bullets, while on the dashboard the identical meaning is a bordered tile, so a user cannot learn one visual key for "series color".

## Proposed

Extract one shared legend primitive (e.g. `lib/core/widgets/chart_legend.dart`) owning the marker size, shape/outline rule, gap and label style, with a `ramp` variant for the heatmap (keeps its cell-sized swatches and Less/More anchors) and a `compact` variant for inline list dots. Replace the five hand-built rows with it. Widget-level only - do not change chart colors, data, or card layout.

## Acceptance

- [ ] Phone 375px: every chart/list legend uses the shared swatch size, gap and label style; the heatmap ramp keeps its cell-sized variant
- [ ] Desktop 1200px+: legends wrap without clipping and stay consistent with the phone rendering
- [ ] No hardcoded marker sizes/gaps remain in the five call sites
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)


## Gate verdict

**BLOCKED.** The required staging command would include work outside this issue. `git add --dry-run -- lib test` listed 164 paths, including these unrelated changes.

```text
add 'lib/core/data/database_migration.dart'
add 'lib/core/data/hive_initializer.dart'
add 'lib/core/services/secure_api_key_service.dart'
```

The heatmap diff also interleaves legend extraction with keyboard focus, scrollbar styling, and a reserved selection readout. The new `ChartRampSwatch` call references `_hasFocus`, which is introduced by the pending keyboard change and is absent on `master`.

For the next handoff, apply only the five legend call-site edits, the shared widget, and the legend tests to a clean `master` baseline. In `daily_activity_heatmap.dart`, replace `_buildLegend` and the swatch rendering while preserving the baseline layout and selection predicate (`entry.date == _selectedDate`). Keep the keyboard, scrollbar, and selection-readout changes in their own patches. Rerun verification on the isolated legend patch.

Scoped analysis reported `No issues found!`. The shared worktree passed all 172 affected widget tests and all 63 dashboard, heatmap, and tutor golden-suite tests.
