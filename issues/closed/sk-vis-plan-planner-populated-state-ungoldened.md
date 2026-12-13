# Planner goldens only capture the empty form - plan content is never rendered

Status: claimed by codex-dec13 at 2026-12-13T00:18:37Z
Shard: plan
Screenshots:
- build/screenshots/20261213-000043-263f1012/planner_screen_en_375_light.png (375px phone, Study Plan tab)
- build/screenshots/20261213-000043-263f1012/planner_screen_en_1200_light.png (1200px desktop, Study Plan tab)
- build/screenshots/20261213-000043-263f1012/planner_calendar_en_375_light.png (375px phone, Calendar tab - empty state)
- build/screenshots/20261213-000043-263f1012/planner_calendar_en_1200_light.png (1200px desktop, Calendar tab - empty state)
- build/screenshots/20261213-000043-263f1012/planner_roadmaps_en_375_light.png (375px phone, Roadmaps tab - empty state)
- build/screenshots/20261213-000043-263f1012/planner_empty_en_375_light.png (375px phone, reference: same empty state)

Source:
- test/features/planner/presentation/planner_screen_golden_test.dart (buildPlannerGolden uses an unseeded FakePlanRepository; tab matrix ~lines 114-130)
- lib/features/planner/presentation/planner_screen.dart (TabBarView, ~lines 354-389)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (StudyPlanTab, ~line 31)
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (CalendarViewWidget, ~line 13)
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (RoadmapsTab, ~line 12)

## Current
Every planner PNG in this run shows the pre-data state. The Study Plan tab renders only the generation form - no plan summary, progress overlay, adherence banner, daily plan cards or subject progress tabs. The Calendar tab renders the same "No study plan yet" empty state as `planner_empty_*`, and the Roadmaps tab renders "No roadmaps yet". `FakePlanRepository` starts with an empty map, so `state.plan == null` and `state.roadmaps.isEmpty` in every matrix cell at every size, locale, theme and text scale. The populated planner stack - what a returning student sees every day - has zero visual coverage; only the empty branches are golden-tested.

## Proposed
Test-level upgrade, no production change:
- Seed the golden fakes with one `PersonalLearningPlan` (a summary, a syllabus goal and a few daily plans with priority topics) and 1-2 `RoadmapModel`s with milestones, so `planner_screen`, `planner_calendar` and `planner_roadmaps` render real content.
- Keep the current empty-state PNGs as their own family (`planner_empty_*`) instead of overloading the tab goldens.
- Add at least en/375/light, en/1200/light and es/375/light for the populated state; the 1.0x/1.5x/2.0x sweep can stay on the empty variant if the populated matrix is too expensive.
- This completes the intent of the closed issue `sk-vis-plan-goldens-miss-calendar-roadmaps-tabs`, whose proposal allowed pumping `CalendarViewWidget`/`RoadmapsTab` directly with fakes when the tab content needs a plan.

## Acceptance
- [ ] Phone 375px: a populated PlannerScreen golden exists (plan + roadmaps seeded) showing the plan summary/progress, at least one daily plan card, the calendar month grid and at least one roadmap card, in en and es
- [ ] Desktop 1200px+: the same populated states render without overflow
- [ ] Existing empty-state PNGs are unchanged (no visual diff)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
