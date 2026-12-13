# Tutor chat chart stretches to 4.4:1 on desktop and its x-axis caption misses the plot centre

Status: claimed by codex at 2026-12-12T19:17:26Z
Shard: flows
Screenshots:
- build/screenshots/20261212-122856-3fadfd55/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-122856-3fadfd55/tutor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-122856-3fadfd55/tutor_screen_en_1920_light.png (1920px desktop)
Source:
- lib/core/widgets/study_chart.dart (StudyChart: plot SizedBox ~lines 71–85, axis caption ~lines 86–93, gutter/plot rect ~lines 237–238)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (RichContentRenderer renders tutor markdown, ~lines 191–197)
- test/features/teaching/presentation/tutor_screen_golden_test.dart (line-chart fixture, ~lines 97–104)

## Current
Measured from the PNGs at 2x: the same line chart renders a 246×166dp plot at 375px (1.48:1) but a 735×166dp plot at 1920px (4.43:1) because the chart width follows the chat bubble while `_PlotPainter`'s drawing area keeps a fixed 210dp height. The identical `y=2x` data therefore shows a visibly flatter slope on desktop. Separately, the x-axis caption is centred on the card rather than the plot: its centre is 27dp left of the plot centre at both 375px and 1920px, because the 62dp y-tick gutter is not accounted for in the caption's alignment.

## Proposed
Keep the plot aspect ratio in a readable band (cap the chart drawing width at ~480dp, or derive the plot height from its width) and paint the axis caption at `plot.center.dx` inside `_PlotPainter` (or inset it by the gutter). Widget-level change in study_chart.dart; no change to the chat bubble or the tutor screen.

## Acceptance
- [ ] Phone 375px: plot aspect stays ~1.5:1 and the x-axis caption is centred under the plot (±2dp)
- [ ] Desktop 1200px+/1920px: plot is width-capped or height-scaled so a `y=2x` line has a visually comparable slope to phone, and the caption stays centred under the plot
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
