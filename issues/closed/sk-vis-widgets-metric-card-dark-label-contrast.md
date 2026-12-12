# MetricCard labels fall below AA contrast in dark mode because GradientContainer doubles its tint alpha

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375px phone, light baseline)
Source:
- lib/core/widgets/gradient_container.dart (GradientContainer, gradient alphas ~lines 19-32)
- lib/core/widgets/stat_tile.dart (StatTile label, ~lines 34-38)
- lib/core/widgets/metric_card.dart (MetricCard, ~lines 26-36)

## Current
`GradientContainer` uses `accent.withValues(alpha: isDark ? 0.5 : 0.3)` (second stop 0.3 vs 0.2) for the
card fill, so in dark mode the tint is roughly double the light-mode strength over an already dark
surface. With the app's purple seed, the first metric card's fill lands in the mid-lavender range
(primary #D0BCFF at 0.5 over the dark surface), while `StatTile`'s label stays `onSurfaceVariant`
(#CAC4D0). The measured contrast for that 14sp label is about 2.5-2.9:1 in dark mode (WCAG AA needs
4.5:1), versus about 4.8-5.7:1 for the same label in light mode. The KPI value above it survives at
3:1+, so it is specifically the caption that becomes unreadable in dark mode - the same shared
widget is legible in one theme and washed out in the other.

## Proposed
Widget-level fix in `GradientContainer`: keep the dark tint at or below the light-mode strength
(e.g. 0.28 -> 0.14 in dark instead of 0.5 -> 0.3), or blend the accent against a fixed surface and
choose alphas that keep `onSurfaceVariant` at >= 4.5:1 across the whole gradient. If the stronger
dark tint is intentional for card identity, then switch the `StatTile` label to `onSurface` in dark
mode. Add a unit assertion for the computed label/background contrast so it cannot regress, and
refresh the dark summary-row golden.

## Acceptance
- [ ] Phone 375px: in `summary_row_en_375_dark.png`, the MetricCard label contrast is >= 4.5:1 at both gradient stops; the light golden is unchanged or improved.
- [ ] Desktop 1200px+: `summary_row_en_1200_dark.png` shows the same ratios (the gradient does not depend on width).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, theme tokens instead of magic colors).
