# Roadmaps tab content ignores the centered desktop column

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: plan
Screenshots:
- build/screenshots/20261212-024849-8a9285ac/planner_roadmaps_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-024849-8a9285ac/planner_roadmaps_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-024849-8a9285ac/planner_roadmaps_en_375_light.png (375px phone, reference)
Source:
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (RoadmapsTab, ~line 34 CTA padding, ~line 70 list padding)
- lib/features/planner/presentation/planner_screen.dart (TabBar, ~line 356)
- lib/core/utils/responsive.dart (ResponsiveUtils.formMaxWidth = 840, line 35; screenPadding, line 84; columnInset, line 81)

## Current
At 1200px the planner tab bar is centered in an 840px column (x 180..1020) and the shared empty state is capped at 520px, but the Roadmaps tab body is not capped at all: `RoadmapsTab` pads with `ResponsiveUtils.screenPadding(context)` (32px at lg) and forces the "Create Roadmap" button to `width: double.infinity`, so the button spans roughly x 32..1168 (1136px wide by 44px tall) with a tiny centered label. The roadmap list uses the same uncapped padding, and the "My Roadmaps" header uses a third inset (fixed 16px). The result is three different content widths in one viewport.

## Proposed
Constrain the Roadmaps tab body to the same column as the rest of the planner. Simplest: wrap the tab's `Column` body (CTA + list) in `Center` + `ConstrainedBox(maxWidth: ResponsiveUtils.formMaxWidth)`, or use `ResponsiveUtils.centeredPadding(context, ResponsiveUtils.screenPadding(context), ResponsiveUtils.formMaxWidth)`. Keep `width: double.infinity` for the CTA only inside that capped column (it then reads as a normal-width primary action), and give the list and the "My Roadmaps" header the same horizontal inset. Widget-level change in `roadmaps_tab.dart`; no layout change on phone (375px < 840px).

## Acceptance
- [ ] Phone 375px: Roadmaps tab unchanged — CTA and cards keep the current full width minus the 12px screen padding.
- [ ] Desktop 1200px+: CTA, section headers and roadmap cards are capped at 840px and left-aligned with the TabBar column (x 180..1020 at 1200px); nothing in the tab body is wider than 840px.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
