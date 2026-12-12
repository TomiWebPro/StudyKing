# Stat tiles are implemented three ways with different icon sizes and value styles

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z (took over from codex-vis-fixes, stale)
Shard: widgets
Screenshots:
- build/screenshots/20261211-090932-cf605d5d/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-090932-cf605d5d/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-090932-cf605d5d/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261211-090932-cf605d5d/summary_row_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSummaryItem, ~line 1189; _buildActivityItem, ~line 1145; call sites ~lines 1024-1065)
- lib/core/widgets/metric_card.dart (MetricCard, ~lines 20-56)
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow -> MetricCard, ~lines 60-96)

## Current
The same element role ("icon over value over caption") is rendered by three different implementations with three different scales:
- `_buildSummaryItem` (practice, top row "0 Questions Today / 8 Due for Review / 2 Subjects"): default 24px icon, `titleMedium` bold value, `verticalSpacing/2` gap, no card chrome.
- `_buildActivityItem` (practice, second row "80% Accuracy / 25 This Week / 0 days Weekly Activity"): 20px icon, `titleSmall` bold value, hard-coded 2px gap, no card chrome.
- `MetricCard` (shared widget used by `SummaryRow`, see `summary_row_en_*`): 28px icon, `titleLarge` bold value, 4px gap, responsive card padding inside a `GradientContainer`.

On `practice_screen_en_375_light.png` both rows sit one above the other, so the icon and number visibly shrink between the first and second row. The first row is also closer in style to the dashboard's `MetricCard` than to the second row on the same screen. `es` labels are longer, so the two different label/value heights also change how each row wraps. This is separate from the open KPI issue (`sk-vis-widgets-kpi-number-type-scale`), which covers only the number type scale: here the whole tile composition is duplicated and the shared `MetricCard` is bypassed.

## Proposed
Widget-level (shared widgets):
1. Add one `StatTile` widget in `lib/core/widgets/` with a single token set: leading icon (20px compact, 28px regular via one `compact` flag), value style from one theme token, label `bodySmall`/`onSurfaceVariant`, and one gap token between icon/value/label.
2. Replace `_buildSummaryItem` and `_buildActivityItem` in `practice_screen.dart` with `StatTile` (compact variant for the activity row), keeping the existing semantic accent colours per metric.
3. Make `MetricCard` compose `StatTile` inside its `GradientContainer` so the dashboard `SummaryRow` and the practice rows share the same internals.
4. Keep any percent/decimal values formatted through the locale-aware helpers in `lib/core/utils/number_format_utils.dart` (never `toStringAsFixed`).

## Acceptance
- [ ] Phone 375px: both stat rows on Practice Mode use the same icon size, value style, label style and vertical gap; `SummaryRow` metrics match the same scale in their card variant
- [ ] Desktop 1200px+: same metrics, no wrapping or clipping of longer `es` labels
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
