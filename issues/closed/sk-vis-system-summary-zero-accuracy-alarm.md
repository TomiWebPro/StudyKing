# No-attempts accuracy reads as an amber 0% alarm, and a failed stats load is silently shown as zeros

Status: claimed by sk-fixer-5h at 2026-12-13T21:59:02Z
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375_dark.png (375px phone, dark)
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-055603-44e9abd6/summary_row_es_375x2.0_light.png (375px phone, es, 2.0x text)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow.build, `overallStats ?? const OverallStats()` ~line 18; accuracy MetricCard ~lines 71-82)
- lib/core/theme/app_theme.dart (AppTheme.progressColor, ~lines 584-591)
- lib/features/dashboard/providers/dashboard_data_providers.dart (dashboardOverallStatsProvider, ~lines 68-80)
- lib/features/dashboard/presentation/dashboard_screen.dart (DashboardCard with errorWidget, ~lines 240-251; `overallStatsData = overallStatsAsync.valueOrNull` ~line 114)
- lib/features/dashboard/data/models/dashboard_models.dart (OverallStats defaults ~lines 54-63; unused `isEmpty` ~lines 80-84)

## Current
All 32 `summary_row` PNGs in this run use the non-zero fixture, so the zero/error state is never
pictured - and that is the gap. In source, `SummaryRow` falls back to `const OverallStats()` when
stats are missing (summary_row.dart:18), so accuracy is `0`. That `0` is fed to
`progressColor(0)` (app_theme.dart:584-591), which lands in the `< 60%` "low attainment" band and
paints the value, the `check_circle` icon and the gradient border of the first tile amber
(`#834600` light / `#FFC46B` dark) while the other four tiles stay neutral. A brand-new profile
(or a wiped one) therefore sees a "failing" amber 0% instead of "no attempts yet".

The same zeros appear on a real failure: `dashboardOverallStatsProvider` converts a failed
`tracker.getOverallStats` into `OverallStats.fromMap({})` (`statsResult.data ?? {}`, line 74)
and returns `null` if it throws (line 78). `DashboardCard` only shows its `ErrorRetryWidget`
for an `AsyncError` (collapsible_card.dart:33-50), so the retry widget wired at
dashboard_screen.dart:243-248 is unreachable for this card, and a load error is indistinguishable
from genuinely empty stats. `OverallStats.isEmpty` already exists but nothing uses it.

## Proposed
Widget-level plus provider-level, no redesign:
- In `SummaryRow`, when `stats.totalAttempts == 0`, render the accuracy tile with a neutral
  accent (`colorScheme.outline` or `primary`), not `progressColor`, and a no-data placeholder
  (e.g. an en-dash via a new ARB key, en + es) instead of `0%`. Keep `progressColor` whenever
  attempts exist, so a real `0%` score still gets the low-attainment color.
- Let `dashboardOverallStatsProvider` surface the failure (return the error / throw) so
  `DashboardCard`'s existing `ErrorRetryWidget` + Retry path is actually reached.
- Add zero-stats and error cells to `summary_row_golden_test.dart`'s matrix so the two states
  are visible in future runs.

## Acceptance
- [ ] Phone 375px: `OverallStats()` renders a neutral accuracy tile with a no-data placeholder, not an amber `0%`, in en and es, light and dark; `accuracy: 0` with `totalAttempts > 0` still renders `0%` in the low-attainment color.
- [ ] Desktop 1200px+: same, five-across layout unchanged; a failed stats load renders the retry widget with a working Retry instead of five zero tiles.
- [ ] `summary_row_test.dart`'s null-stats expectation is updated; no `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules).
