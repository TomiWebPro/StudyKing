# Planner: "Create Study Plan" heading wraps to a lone word at 2.0x on phone

Status: open
Shard: plan
Screenshots:
- build/screenshots/20261214-060025-93b1f683/planner_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-060025-93b1f683/planner_screen_es_375x2.0_dark.png (375px phone, es, 2.0x text)
- build/screenshots/20261214-060025-93b1f683/planner_screen_en_375_light.png (375px phone, 1.0x reference)
Source:
- lib/features/planner/presentation/widgets/study_plan_tab.dart (StudyPlanTab._buildPlanHeader, `Text(l10n.createStudyPlan, style: titleLarge)`, ~line 335)

## Current
At 375px with 2.0x text, the section heading is `titleLarge` (22sp) scaled to 44px. The usable width is 351dp (375 - 12dp gutters), so "Create Study Plan" no longer fits one line and wraps as "Create Study" / "Plan" (the es golden wraps "Crear plan de" / "estudio"). The second line carries a single short word and the heading block grows from one line to two (~56dp extra at this scale), pushing the subject-mode toggle and the whole creation form down on an already scroll-heavy phone layout. At 1.0x and 1.5x the heading stays on one line, so this is purely a 2.0x regression.

## Proposed
Widget-level change in `StudyPlanTab._buildPlanHeader`: keep the heading legible but stop a two-word section label from inflating at 2.0x. Two implementation options a builder can pick from:
- Preferred: wrap the heading `Text` in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.5)` (at 1.5x, en is ~280dp and es ~330dp, both fit the 351dp line), matching the app's existing practice of clamping non-content chrome (AppBar/TabBar clamp to 2.0).
- Alternative: at `isXs` when `MediaQuery.textScalerOf(context).scale(16) > 24`, render the heading with `titleMedium` instead of `titleLarge`.
Do not clamp the form fields or the segmented control - body content must keep the full 2.0x scale.

## Acceptance
- [ ] Phone 375px at 2.0x (`en` and `es`, light and dark): the heading has no single-word second line and the first form control starts at least 40dp higher than in the current goldens
- [ ] Phone 375px at 1.0x/1.5x and desktop 1200px+ (`planner_screen_en_1200x2.0_light.png`): heading and form geometry unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
