# Planner Study tab ends at ~475dp on every viewport, leaving 40-56% of the screen empty when no plan exists

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200x2.0_light.png (1200px, text scale 2.0)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (CustomScrollView, ~lines 248-272)
- lib/features/planner/presentation/widgets/daily_plans_section.dart (empty sliver when `plan == null`, ~lines 24-25)
- lib/features/planner/presentation/planner_screen.dart (Calendar tab empty state, ~lines 378-402)

## Current
In the no-plan state the Study tab paints nothing after the "Generate Plan" button: in all en/es, light/dark variants the last non-background row is at y≈945-953 device px (≈473-477dp) regardless of viewport height. That is ~59% of the 375x800 phone viewport and ~44% of the 1920x1080 desktop viewport; everything below is empty background. `DailyPlansSection` returns an empty `SliverToBoxAdapter` when `plan == null`, and the Study tab adds no empty-state content of its own. The Calendar tab, in the same no-plan state, shows a centered icon + "No study plan yet" + a "Create Study Plan" button that jumps to this very tab - so the destination of that button is the emptiest of the two screens.

## Proposed
Keep the form top-aligned on phone, but make the no-plan Study tab fill and balance the viewport on larger screens:

- In `StudyPlanTab.build`, when `state.plan == null`, wrap the existing form column in a `SliverFillRemaining(hasScrollBody: false, child: Align(alignment: Alignment.center, child: ...))` (inside the same `centeredPadding`), so the form is vertically centered on md/lg instead of hugging the top of a 1080dp-tall window.
- On xs keep the current top alignment (the form already fills most of a phone viewport).
- Use `LayoutBuilder` + `ConstrainedBox(minHeight: constraints.maxHeight)` rather than a bare `Center` so the content still scrolls (no RenderFlex overflow) at text scale 2.0.
- Optional (if vertical centering is undesired): render the Calendar-style empty-state block under the form instead, reusing `l10n.noStudyPlanYet`.

`DailyPlansSection` can keep its empty sliver; this is a layout change in `study_plan_tab.dart` only.

## Acceptance
- [ ] Phone 375px: layout unchanged (form still top-aligned, CTA reachable without scrolling at 1x)
- [ ] Desktop 1200px/1920px: the form column is vertically centered; empty space below the last element is ≤35% of the viewport height (currently ~56% at 1920x1080)
- [ ] Text scale 2.0 at 1200px: no RenderFlex overflow; content remains scrollable
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate the planner goldens)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
