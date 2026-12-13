# Tutor chat chart becomes illegible at 2.0x text scale

Status: claimed by codex at 2026-12-12T19:17:32Z
Shard: system
Screenshots:
- build/screenshots/20261212-125734-2811a8ba/tutor_screen_en_375_light.png (375px phone, 1.0x, for comparison)
- build/screenshots/20261212-125734-2811a8ba/tutor_screen_en_375x2.0_light.png (375px phone, text scale 2.0)
- build/screenshots/20261212-125734-2811a8ba/tutor_screen_en_1200_light.png (1200px desktop, 1.0x, for comparison)
- build/screenshots/20261212-125734-2811a8ba/tutor_screen_en_1200x2.0_light.png (1200px desktop, text scale 2.0)
Source:
- lib/core/widgets/study_chart.dart (StudyChart: title Text ~lines 41-45, legend Wrap ~47-69, fixed `SizedBox(height: 210)` plot ~71-85, `_PlotPainter` scaler clamp ~line 218, gutter ~line 237, x-label skip rule ~line 281)
- lib/core/widgets/rich_content_renderer.dart (chart block -> StudyChart, ~line 88)

## Current

At 2.0x text scale the StudyChart inside a tutor chat bubble stops being readable, while the identical chart is fully legible at 1.0x:

- 375x2.0: OCR of the title area returns a garbled overlapping mass instead of "Comparing slopes" (crop of y≈1240-1310 shows the title glyphs painted over each other), and none of the legend (A/B), y-tick values, x-axis labels or the "View data" row are readable in the viewport.
- 1200x2.0: the title is legible, but the y-axis tick values (7, 5.5, 4, 2.5, 1), the x-axis labels (0 1 2 3 / x) and the "View data" row are all lost/garbled, even though the same content is present at 1200x1.0.
- The plot is a fixed 210dp-tall box (`SizedBox(height: 210)`, study_chart.dart:71-73) while the in-plot labels scale with the ambient text scaler clamped at 1.6 (line 218) and the y-gutter is `min(width * .35, scaler.scale(62))` (line 237); the title/legend/ExpansionTile are normal Column children and double with the scaler. At 2.0x the fixed 166dp drawing area can no longer fit the scaled labels, so labels are skipped (`if (left < previous + 5) continue;`, line 281) or collide.

This is distinct from the open `sk-vis-flows-tutor-chart-aspect-and-axis-caption`, which covers the plot aspect ratio at desktop widths and the x-axis caption centring, not text-scale legibility.

## Proposed

Make StudyChart text-scale safe at the widget level:
- Clamp in-plot text to 1.0x (`TextScaler.noScaling` for `_PlotPainter` labels and legend) since the chart is a graphic and the `StudyTable` under "View data" is the accessible text alternative, and/or derive the plot height from the effective label scale (e.g. `210 * max(1, fontScale)`) so labels never have to be dropped.
- Give the title a guaranteed single line (`maxLines: 1`, ellipsis) or a proper multi-line height so it can never overlap itself at narrow widths; keep the legend and ExpansionTile reachable.
- As a fallback for very large scales, render the compact title + StudyTable instead of the plot.

## Acceptance
- [ ] Phone 375px at 2.0x: chart title is legible (no overlapping glyphs), legend is readable, and "View data" is visible/reachable.
- [ ] Desktop 1200px+ at 2.0x: y-axis and x-axis labels are visible and non-overlapping, matching the 1.0x chart content.
- [ ] At 1.0x the chart pixels are unchanged at 375px and 1200px.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
