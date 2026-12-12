# Heatmap day cells are ~16px touch targets, far below the 48px minimum

Status: claimed by codex-study at 2026-12-12T10:38:13Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-082715-cb781f6f/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261212-082715-cb781f6f/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2x text)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (weeks(): SizedBox.square(dimension: rowPitch) + GestureDetector ~lines 257-292; cellSize ~line 175)
- lib/core/utils/responsive.dart (ResponsiveUtils.minTouchTarget = 48.0, ~line 190)

## Current
Each day is a `SizedBox.square(dimension: rowPitch)` containing a `GestureDetector(behavior: HitTestBehavior.opaque)` around a 14dp swatch. `rowPitch = max(14, labelSmall line height) + 2`, which measures ~16dp at 1x text and ~22dp at 2x (axis labels are clamped to 1.4x), so the tappable area is about 16x16dp - roughly one ninth of the project's own `minTouchTarget` (48dp), and below even WCAG 2.5.8's 24x24 AA minimum. Adjacent cells are separated by only 2dp, so a near-miss selects the neighbouring day. Screen-reader users get `onIncrease`/`onDecrease`, but sighted touch users have no equivalent larger control.

## Proposed
Widget-level, in `daily_activity_heatmap.dart`: keep the 14dp swatch, but give each day a non-overlapping hit area of at least 24x24dp (ideally 48x48 via `ResponsiveUtils.ensureMinTouchTarget`) by raising the cell pitch to >= 24dp and centering the swatch inside the larger cell. The grid is already horizontally scrollable, so extra width costs nothing structurally; the month band already positions labels with `rowPitch`, so it stays aligned. If product rejects the wider pitch, add a tappable day-details affordance (e.g. a larger footer button opening the selected day) and document the exception in the issue.

## Acceptance
- [ ] Phone 375px: every day cell exposes a hit area >= 24x24 logical px at 1x text scale (>= 48x48 where the layout allows), with no overlap between adjacent cells
- [ ] Phone 375px at 2x text: hit area is not smaller than at 1x and the card does not overflow
- [ ] Desktop 1200px+: all weeks still render/scroll as today and month labels stay aligned with their weeks
- [ ] A widget test asserts the rendered day target size
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
