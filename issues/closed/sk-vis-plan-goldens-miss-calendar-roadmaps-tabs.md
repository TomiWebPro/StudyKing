# Planner goldens only ever capture the Study Plan tab - Calendar and Roadmaps are never rendered

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_375_light.png (375px phone, Study Plan tab only)
- build/screenshots/20261211-114052-2ae33312/planner_screen_en_1200_light.png (1200px desktop, Study Plan tab only)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_light.png (375px phone, es, Study Plan tab only)

Source:
- lib/features/planner/presentation/planner_screen.dart (TabBar/TabBarView with 3 tabs: Study Plan, Calendar, Roadmaps, ~338-408)
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (CalendarViewWidget)
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (RoadmapsTab)
- test/features/planner/presentation/planner_screen_golden_test.dart (renders PlannerScreen without tapping any tab, ~127-150)

## Current
Every planner PNG in the run (375/768/1200/1440/1920, en/es, light/dark, 1.0x/1.5x/2.0x) shows the default Study Plan tab with the generation form. The screen has three tabs, but the golden test never taps the tab bar, so the Calendar tab (`CalendarViewWidget`, including month grid, day cells and the empty "no study plan yet" state) and the Roadmaps tab (`RoadmapsTab`, roadmap cards, create/edit dialogs) are visually unverified. Regressions in those tabs - e.g. the calendar grid overflowing at 375, the Roadmaps empty state or card spacing - cannot be caught by the current PNG set.

## Proposed
Test-level upgrade (no production code change required):
- In `planner_screen_golden_test.dart`, after the first render, tap the Calendar and Roadmaps tabs (`tester.tap(find.text(...))` + `pumpAndSettle`) and export one PNG per tab for at least en/375/light and en/1200/light (dark variants optional), or pump `CalendarViewWidget`/`RoadmapsTab` directly with the same fakes when the tab content needs a plan.
- Name the files `planner_screen_calendar_*` / `planner_screen_roadmaps_*` so the plan scout and builders can tell them apart from the Study Plan tab.

## Acceptance
- [ ] Phone 375px: Calendar tab PNG exists and shows the month grid (or the empty-plan state) without overflow
- [ ] Desktop 1200px+: Roadmaps tab PNG exists and shows the roadmap list/empty state
- [ ] The existing Study Plan tab PNGs are unchanged (no visual diff)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
