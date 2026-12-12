# Planner days/hours inputs stay stacked full-width on 768px tablets
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z (took over from codex-vis-fixes, stale)
Shard: plan
Screenshots:
- build/screenshots/20261211-102736-b2b79260/planner_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-102736-b2b79260/planner_screen_en_768_dark.png (768px tablet, dark)
- build/screenshots/20261211-102736-b2b79260/planner_screen_es_768_light.png (768px tablet, es)
- build/screenshots/20261211-102736-b2b79260/planner_screen_en_1200_light.png (1200px desktop, reference)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (LayoutBuilder for the Days/Hours pair, ~lines 385-411; `final narrow = ResponsiveUtils.breakpointOf(context).isMobile;` ~line 387)
- lib/core/utils/responsive.dart (ScreenBreakpoint.isMobile, ~line 13; xsMax 600 / smMax 840, ~lines 18-20)

## Current
At 768px the screen is in the `sm` band, so `isMobile` is true and the Days-per-week and Hours-per-day `TextField`s render in a `Column` at full form width (each roughly 730px wide, stacked with a vertical gap). Both inputs take only 1-3 digits, so the stacked layout wastes a whole field height and makes them visually indistinguishable from the primary form fields. The side-by-side `Row` branch only appears at 840px+; at 1200px the pair is correctly two half-width fields.

## Proposed
Choose the pair layout from the space actually available instead of the screen breakpoint. Inside the existing `LayoutBuilder`, use `constraints.maxWidth >= 480` (the two fields plus gap need well under that) for the `Row` branch and fall back to the `Column` only on narrower widths:
- Phone 375px: keep the stacked `Column`.
- Tablet 768px and desktop 1200px+: render Days and Hours `Expanded` side by side, as the 1200px golden already does.
Keep the same `OutlineInputBorder` decoration and `verticalSpacing` gap in both branches.

Widget-level change in `study_plan_tab.dart`; `ResponsiveUtils` does not need to change.

## Acceptance
- [ ] Phone 375px: Days/Hours remain stacked full width, no overflow
- [ ] Tablet 768px: Days/Hours render side by side, each about half the form width, labels intact in en and es
- [ ] Desktop 1200px+: unchanged side-by-side layout
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
