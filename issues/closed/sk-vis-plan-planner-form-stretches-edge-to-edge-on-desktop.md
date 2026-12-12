# Planner creation form stretches edge-to-edge on desktop
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z (took over from codex-vis-fixes, stale)
Shard: plan
Screenshots:
- build/screenshots/20261211-073342-284d9552/planner_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-073342-284d9552/planner_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-073342-284d9552/planner_screen_es_1920_light.png (1920px desktop, es)
- build/screenshots/20261211-073342-284d9552/planner_screen_en_375_light.png (375px phone, reference)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (StudyPlanTab body `CustomScrollView` + header, ~line 224)
- lib/core/utils/responsive.dart (ResponsiveUtils.screenPadding, ~line 30)

## Current
On wide screens the plan-creation form only gets outer padding (32px at >=1200) and otherwise fills the viewport. At 1920 the "Course/Subject" dropdown, "Plan name" field and the Days/Hours row are each ~1856px wide, and the "Create Study Plan" title and "Subjects" button sit at opposite ends of that width. Fields that wide are hard to scan, and the left-aligned "Generate Plan" button looks lost. The 375px phone render shows the intended compact form.

## Proposed
Cap the form column at a readable width on large screens:
- Add `static const double contentMaxWidth = 840;` (the existing `smMax`) plus a small `constrainedContent(Widget child)` helper to `ResponsiveUtils`, returning `Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: contentMaxWidth), child: child))`.
- In `StudyPlanTab.build`, wrap the header sliver content (`_buildPlanHeader`) with that helper inside the existing `SliverPadding`; keep the current screen padding. Leave `DailyPlansSection` full width or apply the same cap for consistency.

Screen-level change in `study_plan_tab.dart` + helper in `responsive.dart`.

## Acceptance
- [ ] Phone 375px: unchanged - the form fills the padded width and Days/Hours stay stacked
- [ ] Desktop 1200px+: the form column is centered and at most 840px wide; the Days/Hours row still renders side-by-side inside the cap and nothing overflows
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
