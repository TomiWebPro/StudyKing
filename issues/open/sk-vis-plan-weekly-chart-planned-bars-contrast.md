# Weekly activity chart: "Planned" bars and legend swatch are nearly invisible in light theme (1.23:1)

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-020428-ce4b800a/planner_populated_progress_en_375_light.png (375px phone)
- build/screenshots/20261214-020428-ce4b800a/planner_populated_progress_es_375_light.png (375px phone, es)
- build/screenshots/20261214-020428-ce4b800a/planner_populated_progress_en_1200_light.png (1200px desktop)
Source:
- lib/features/planner/presentation/widgets/progress_overlay_widget.dart (ProgressOverlayWidget._buildWeeklyChart, bar() ~line 141; legend swatch ~line 212)
- lib/features/planner/presentation/widgets/progress_overlay_widget.dart (ProgressOverlayWidget._buildTodayProgress, LinearProgressIndicator ~line 102)
- lib/core/theme/app_theme.dart (light ColorScheme primaryContainer 0xFFC2F2E6 ~line 441; surfaceContainerHighest 0xFFDBE7E1 ~line 458; outline 0xFF647B76 ~line 459)

## Current
In the Weekly chart the "Planned" series is filled with `colorScheme.primaryContainer` (#C2F2E6) on the white card surface: measured **1.23:1** contrast (the "Actual" series is `primary` #00665D at 6.87:1, so only one of the two series is visible). The 8×8 legend swatch for "Planned" uses the same fill, so the legend promises a series the eye cannot see. The same card's Today progress track (`surfaceContainerHighest` #DBE7E1) measures **1.27:1**. WCAG 2.2 §1.4.11 requires ≥3:1 for non-text graphics that convey information.

## Proposed
Widget-level change in `progress_overlay_widget.dart` only:
- Give the planned bar a ≥3:1 boundary instead of relying on the pale fill: keep the `primaryContainer` fill and add `Border.all(color: theme.colorScheme.primary, width: 1)` (same top radius), or switch the fill to `theme.colorScheme.outline` (#647B76, 4.53:1) if a solid series is preferred. Apply the identical treatment to the legend swatch.
- Set the Today progress track `backgroundColor` to `theme.colorScheme.outline` (or keep `surfaceContainerHighest` plus a 1 px `outline` border) so the 0 % track is visible - same fix that was accepted for `LessonProgressBar` in sk-vis-flows-tutor-progress-track-contrast.
No geometry change: bars stay 12 dp wide with a 2 dp gap and 60 dp max height; the per-day semantics label (weekday, actual minutes, planned minutes) is unchanged.

## Acceptance
- [ ] Phone 375px light: measured contrast of the planned bars and the legend swatch against the card is ≥3:1; actual bars stay ≥4.5:1
- [ ] Desktop 1200px+ light: same contrast holds; no layout shift (bar widths/gaps/heights unchanged)
- [ ] Dark theme: planned and actual series stay distinguishable (planned boundary ≥3:1)
- [ ] Weekly chart semantics unchanged (each day still announces weekday, actual and planned minutes)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (uses theme colour roles, no hardcoded colours)
