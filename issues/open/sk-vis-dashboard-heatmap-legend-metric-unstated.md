# Heatmap legend encodes an opaque composite score that no label or tooltip explains

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261213-024214-88de2320/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261213-024214-88de2320/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (cell level from `compositeScore` ~lines 298-304; `_buildLegend` ~lines 450-475; `_tooltipText`/`_semanticLabel` ~lines 477-496)
- lib/core/services/study_progress_tracker.dart (getDailyTrend composite formula ~lines 396-417)

## Current
The only explanation of the grid is the legend "Less [five swatches] More" ("Menos ... Más" in es). A cell's shade is `(compositeScore * 4).ceil()`, where `compositeScore = 0.4 * attempts/maxAttempts + 0.3 * accuracy + 0.2 * focusSeconds/maxFocus + 0.1 * sessions/maxSessions` (normalized against the max in the loaded window). Tapping a day reports attempts, accuracy, focus and sessions - none of them the composite - so a user cannot map any shade to any number the card shows, and the same day's shade changes when other days in the window change because the score is normalized. The legend is unitless, so "More" could plausibly mean more questions, more time or better accuracy.

## Proposed
Make the encoding and the readout agree (widget-level change in `daily_activity_heatmap.dart`):
- Option A (simplest): derive the level from `attempts` (the first number in the existing tooltip) instead of `compositeScore`, and keep the tooltip as is.
- Option B: keep the composite, but state it: label the ramp ("Less activity" / "More activity") and include the score or a breakdown in the day detail and semantics label.
Add the chosen wording as ARB keys in en and es; do not reuse the weekday/month formats.

## Acceptance
- [ ] Phone 375px: every shade level in the grid corresponds to a quantity that is stated in the legend and shown in the day detail; en and es.
- [ ] Desktop 1200px+: same mapping, legend still right-aligned and matching the cell size; no overflow at 2.0x text scale.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n keys in en+es, .normalized where strings are compared)

## Gate verdict

**BLOCKED**. Targeted `flutter analyze` reported `No issues found!`. The heatmap golden test passed all 4 cases, and the dashboard, heatmap, and chart-legend widget tests passed all 92 cases. The gate's staging command would include unrelated changes in this single-issue commit. `git add --dry-run lib test` listed 180 paths, including:

```text
add 'lib/core/constants/app_api_config.dart'
add 'lib/core/constants/security_config.dart'
add 'lib/core/data/database_migration.dart'
```

Reapply the heatmap fix on a clean `master` worktree. Limit the patch to using `entry.attempts` for the five shade bands, showing the localized question counts in the legend and day detail, and covering those bands in the English and Spanish widget tests. Verify the isolated patch with the heatmap golden test.
