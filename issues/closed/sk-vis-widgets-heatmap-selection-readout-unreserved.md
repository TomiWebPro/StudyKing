# Heatmap appends the selected-day readout below the legend, so the first tap grows the widget

Status: claimed by sk-fixer-5h at 2026-12-13T23:30:39Z
Shard: widgets
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375_light.png (375px phone - legend is the last row)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_1200_light.png (1200px desktop - legend is the last row)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375x2.0_light.png (375px phone, 2.0x text)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (_buildGrid readout, ~lines 400-409; _semanticLabel, ~lines 490-496)
- lib/l10n/app_en.arb (heatmapTooltip, ~line 3049)
- lib/l10n/app_es.arb (heatmapTooltip, ~line 3043)

## Current

Every golden ends at the legend: the widget has no slot reserved for the selected-day readout. In the source, the first tap on a cell (`_selectedDate != null`) appends a `Text` carrying the full tooltip string ("Dec 13, 2026: 5 questions, 80% accuracy, 12 min focus, 2 sessions", `bodySmall`, no `maxLines`) below the legend in the same `Column`. The heatmap therefore grows by one line at 1200px and wraps at phone width (longer in `es` and at 2.0x text), pushing every card below it on the dashboard; the readout also cannot be dismissed once shown.

## Proposed

Reserve the readout space so selection never changes the heatmap's height - a widget-level change in `daily_activity_heatmap.dart`:
- Put the readout on the legend line (legend at start, readout at end) or give it a fixed-height slot sized from a `TextPainter` for the worst-case locale/scale.
- Clamp with `maxLines: 1` at >= 600px and `maxLines: 2` at phone width plus `TextOverflow.ellipsis`, styled with `labelStyle` (`onSurfaceVariant`) so it matches the legend.
- Keep `Semantics(liveRegion: true)` announcing the full, untruncated string.
- Tapping the already-selected cell clears the selection.

## Acceptance

- [ ] Phone 375px: tapping any cell leaves the heatmap's outer height unchanged (widget test asserts identical size before/after tap); readout wraps to at most 2 lines with ellipsis.
- [ ] Desktop 1200px+: tapping any cell leaves the heatmap's outer height unchanged; readout is a single line.
- [ ] `es` at 2.0x text does not exceed the reserved slot.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules - locale-aware date/number formatting)
