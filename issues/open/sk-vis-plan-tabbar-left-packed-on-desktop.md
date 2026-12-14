# Planner tab row stays left-packed and half-empty at 1.5x/2.0x on desktop

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-074816-c9d8aa4d/planner_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text)
- build/screenshots/20261214-074816-c9d8aa4d/planner_screen_en_1200x1.5_light.png (1200px desktop, 1.5x text)
- build/screenshots/20261214-074816-c9d8aa4d/planner_screen_es_1200x2.0_light.png (1200px desktop, es, 2.0x text)
- build/screenshots/20261214-074816-c9d8aa4d/planner_screen_en_1200_light.png (1200px desktop, 1.0x reference)
Source:
- lib/features/planner/presentation/planner_screen.dart (TabBar in `AppBar.bottom`, `isScrollable` ~line 328, `tabAlignment` ~lines 329-331)

## Current
On desktop the tab row flips to scrollable purely because of text scale: `isScrollable: MediaQuery.textScalerOf(context).scale(16) > 18`. At 1200px with 1.5x/2.0x text that condition is true, so the three tabs ("Plan", "Calendar", "Roadmaps" - same in `es` with "Plan", "Calendario", "Rutas") are packed from the left edge of the 840dp form column with only the 4/12dp label padding. In the 2.0x golden the labels end around x≈550dp of the 180..1020dp column, leaving roughly 470dp - more than half the tab row - empty on the right. At 1.0x the same tabs are evenly spread across the column (label centres around 320/600/880dp), so the layout jumps between 1.0x and 1.5x/2.0x on a screen that is wide enough for all three labels at every scale. The phone case was addressed separately (gutter padding), but this desktop half is still present in the current run.

## Proposed
Widget-level change in `planner_screen.dart`:
- Preferred: measure the scaled tab labels (e.g. with a `TextPainter` using the TabBar `labelStyle` and `textScaler`) against the available tab-bar width minus the horizontal padding, and set `isScrollable`/`tabAlignment` from that result instead of from text scale alone.
- Minimum fix: only make the TabBar scrollable on mobile, e.g. `isScrollable: MediaQuery.textScalerOf(context).scale(16) > 18 && ResponsiveUtils.breakpointOf(context).isMobile`, keeping `TabAlignment.fill` on desktop at every text scale. Keep the current horizontal gutter padding for the phone case.
Add a widget test for 1200px at 1.5x/2.0x asserting the three tab centres are spread across the form column (not clustered at the start).

## Acceptance
- [ ] Desktop 1200px at 1.0x/1.5x/2.0x (`en` and `es`): the three tabs stay evenly spread across the 840dp form column, matching the 1.0x layout
- [ ] Phone 375px at 1.0x/1.5x/2.0x: the first tab still starts on the 12dp screen gutter and no label is cut mid-word (current fixed behaviour preserved)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
