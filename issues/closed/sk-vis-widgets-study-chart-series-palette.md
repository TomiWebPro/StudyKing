# StudyChart paints a neutral series with the error color and overflows at 5+ series

Status: claimed by codex at 2026-12-12T19:17:20Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-151534-65833d88/tutor_screen_en_375_light.png (375px phone, chart card in the tutor content)
Source:
- lib/core/widgets/study_chart.dart (StudyChart legend/plot, ~lines 26, 51-67, 71-93, 286-290)
- lib/core/widgets/rich_content_renderer.dart (StudyChart call site, ~line 88)
- lib/core/widgets/mermaid_diagram.dart (StudyChart call site, ~line 56)

## Current

`StudyChart` hard-codes its categorical palette as `[cs.primary, cs.tertiary, cs.secondary, cs.error]` (line 26), so the fourth data series of any chart - a neutral series such as a topic or phase, not a failure - is painted in `colorScheme.error`. In `tutor_screen_en_375_light.png` the chart card's legend shows four swatches and the last one is the red error dot, which reads as "this series is bad" rather than "this is series 4". The same fixed-length list is indexed by both the legend loop (line 55) and the painter (lines 288-290), so a chart with five or more series throws `RangeError`, and rich content can produce any number of series from an LLM response. Inside the same card the chart chrome also mixes three type roles: the legend is bold `labelLarge`, the tick labels are `labelSmall` (lines 78-80) and the x-axis caption is bold `titleSmall` (lines 86-93). The palette defect is in the source, not the golden fixture, so it is independent of the theme the goldens render with.

## Proposed

Widget-level, confined to `StudyChart` and a new chart palette token:

- Add one documented chart palette (e.g. `AppTheme.chartSeriesColors` or a `ChartTheme` ThemeExtension) with at least six categorical colors derived from the brand palette and never including `error`; cycle with `colors[i % colors.length]` in both the legend and `_PlotPainter` so any series count renders. Reserve `error` for a series that is explicitly flagged as a failure by the caller, if such a case exists.
- Use one chart typography scale for the card chrome: legend `labelMedium` at regular weight, axis ticks `labelSmall`, x-axis caption `labelMedium`; keep the title at `titleMedium`. Do not change the locale-aware `NumberFormat` use.
- Keep the `Card` container and the table as they are; do not change card colors, radius or padding here (that is the separate card-boundary issue).
- Add a widget test with a five-series `StudyChartData` so the overflow cannot come back.

## Acceptance

- [ ] Phone 375px: every legend swatch and plotted series uses a categorical palette color (no `colorScheme.error`), and the legend no longer renders in a heavier type role than the axis ticks
- [ ] Desktop 1200px+: the legend wraps without clipping and a five-series chart renders without a `RangeError`
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
